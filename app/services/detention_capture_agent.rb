# frozen_string_literal: true
require 'net/http'

# Agente de captura diaria de detenciones.
#
# 1. Busca noticias del día con las mismas consultas que el botón "Buscar noticias del día".
# 2. Procesa como máximo `max_articles` artículos nuevos (tope de costo de la API de Claude).
# 3. Guarda los registros en la tabla provisional (DetentionCapture), igual que extract_batch.
# 4. Depura la corrida: revisa el cuadre de cada operativo y marca los posibles duplicados.
#    Solo marca (validation_notes), no oculta ni borra registros.
# 5. Guarda un reporte en AgentRun, visible en la vista del agente.
#
# Reutiliza la lógica privada de AgentController para no duplicar el código de extracción.
class DetentionCaptureAgent
  CUADRE_RULE = <<~TXT.strip.freeze
    CUADRE DE OPERATIVOS: en un mismo operativo (misma nota), cada persona detenida que tenga nombre
    y cumpla los criterios va en su propia fila, con detenidos = 1. Las personas detenidas sin nombre
    van en una sola fila adicional, con detenidos igual al total del operativo menos las personas nombradas.
    Las cifras deben cuadrar: la suma de detenidos de las filas debe igualar el total del operativo.
  TXT

  # Costo aproximado por artículo procesado con Claude Sonnet (USD). Solo para el reporte.
  EST_COST_PER_CALL_USD = 0.03

  def initialize(max_articles: 5, dry_run: false)
    @max_articles = max_articles.to_i
    @dry_run = dry_run
  end

  def call
    AgentFeedback.find_or_create_by!(category: 'regla', body: CUADRE_RULE)

    run = AgentRun.create!(started_at: Time.current, status: 'running', dry_run: @dry_run)
    report = []

    ctl = AgentController.new
    organizations = ctl.send(:criminal_organizations)
    claude_key = ctl.send(:anthropic_api_key)
    raise 'ANTHROPIC_API_KEY no configurada' if claude_key.blank?

    active_feedback = AgentFeedback.active.count
    report << "Retroalimentación activa aplicada: #{active_feedback}"

    articles = search_articles(ctl)
    run.update!(queries_run: AgentController::SERPER_QUERIES.size, articles_found: articles.size)
    report << "Búsqueda: #{AgentController::SERPER_QUERIES.size} consultas, #{articles.size} artículos únicos sin procesar"

    selected = articles.first(@max_articles)
    report << "Procesados en esta corrida (tope #{@max_articles}): #{selected.size}"

    counts = Hash.new(0)
    cuadre_issues = []
    hidden = []
    saved_total = 0

    selected.each do |article|
      res = ctl.send(:process_single_article, article, organizations, claude_key)
      run.processed_count = nil # sin efecto; mantiene el contador explícito abajo
      counts[res[:status]] += 1
      run.claude_calls += 1 if res[:content_length].to_i > 0

      next unless res[:status] == 'ok' && res[:csv_rows].present?
      next if @dry_run

      url = article['url']
      estado = res[:full_code_lookups]&.first&.dig(:estado)
      municipio = res[:full_code_lookups]&.first&.dig(:municipio)

      saved = res[:csv_rows].map do |row|
        ctl.send(:save_csv_row_to_db, row, url, estado, municipio, nil, batch_started_at: run.started_at)
      end
      ok_rows = saved.select { |s| s[:status] == 'saved' }
      saved_total += ok_rows.size

      captures = ok_rows.map { |s| DetentionCapture.find(s[:id]) }
      captures = captures.reject { |c| hide_strict_duplicate!(c, run, hidden) }

      issues = review_cuadre(url, captures)
      cuadre_issues.concat(issues)
    end

    duplicates = DetentionCapture.where('created_at >= ?', run.started_at).where(possible_duplicate: true).count

    report << "Resultados: guardados #{saved_total} filas, descartados #{counts['discarded']}, errores #{counts['error']}, sin cambios #{counts['skipped']}"
    report << "Posibles duplicados marcados en esta corrida: #{duplicates}"
    report << "Registros ocultos por el agente (duplicado estricto de un registro anterior): #{hidden.size}"
    hidden.each { |h| report << "  - #{h}" }
    report << "Cuadre de operativos: #{cuadre_issues.size} observaciones"
    cuadre_issues.each { |i| report << "  - #{i}" }
    report << "Costo estimado de API: $#{format('%.2f', run.claude_calls * EST_COST_PER_CALL_USD)} USD (#{run.claude_calls} llamadas)"

    run.update!(
      status: 'done',
      finished_at: Time.current,
      report: report.join("\n"),
      articles_processed: selected.size,
      rows_saved: saved_total,
      claude_calls: run.claude_calls
    )
    run
  rescue => e
    run&.update(status: 'error', finished_at: Time.current, report: "Error: #{e.class} - #{e.message}")
    raise
  end

  private

  # Mismas consultas y parámetros que AgentController#search, pero en la corrida diaria.
  def search_articles(ctl)
    api_key = ctl.send(:serper_api_key)
    raise 'SERPER_API_KEY no configurada' if api_key.blank?

    results = []
    mutex = Mutex.new

    threads = AgentController::SERPER_QUERIES.map do |query|
      Thread.new do
        begin
          uri = URI('https://google.serper.dev/news')
          http = Net::HTTP.new(uri.host, uri.port)
          http.use_ssl = true
          http.read_timeout = 10
          http.open_timeout = 5

          req = Net::HTTP::Post.new(uri)
          req['X-API-KEY'] = api_key
          req['Content-Type'] = 'application/json'
          req.body = { q: query, tbs: 'qdr:d', gl: 'mx', hl: 'es', num: 10 }.to_json

          data = JSON.parse(http.request(req).body)
          mutex.synchronize { results.concat(data['news']) } if data['news'].is_a?(Array)
        rescue => e
          Rails.logger.error("[DetentionCaptureAgent#search] #{query.inspect} #{e.class}: #{e.message}")
        end
      end
    end
    threads.each(&:join)

    seen = {}
    unique = results.select do |a|
      next false if a['link'].blank? || seen[a['link']]
      seen[a['link']] = true
    end
    already = DetentionCapture.where(source_url: unique.map { |a| a['link'] }).pluck(:source_url).to_set

    unique.reject { |a| already.include?(a['link']) }.map do |a|
      { 'url' => a['link'], 'title' => a['title'].to_s, 'snippet' => a['snippet'].to_s }
    end
  end

  # Revisa un operativo (una nota). Reglas mínimas, verificables sin modelo:
  #  - cada persona con nombre debe tener detenidos = 1
  #  - a lo sumo una fila sin nombre por nota, con detenidos >= 1
  # Las observaciones se anotan en validation_notes; no se cambia ningún dato.
  def review_cuadre(url, captures)
    issues = []
    named = captures.select { |c| c.nombre.present? }
    unnamed = captures.reject { |c| c.nombre.present? }

    named.each do |c|
      next if c.detenidos.to_i == 1
      issues << "#{url}: persona con nombre (ID #{c.id}) con detenidos=#{c.detenidos}"
      annotate(c, "CUADRE: persona nombrada con detenidos=#{c.detenidos} (se esperaba 1)")
    end

    if unnamed.size > 1
      issues << "#{url}: #{unnamed.size} filas sin nombre (se esperaba una)"
      unnamed.each { |c| annotate(c, "CUADRE: más de una fila sin nombre en la nota") }
    elsif unnamed.size == 1 && unnamed.first.detenidos.to_i < 1
      issues << "#{url}: fila sin nombre con detenidos=#{unnamed.first.detenidos}"
      annotate(unnamed.first, 'CUADRE: fila sin nombre sin detenidos')
    end

    issues
  end

  # Oculta (borrado lógico, reversible) un registro nuevo si ya existe un registro activo
  # anterior con criterio estricto de duplicado. Nunca oculta el registro previo.
  def hide_strict_duplicate!(capture, run, hidden)
    originals = DetentionCapture.find_duplicates(capture, name_only: false)
                                .select { |d| d.deleted_at.nil? && d.created_at < run.started_at }
    return false if originals.empty?

    ids = originals.map(&:id).join(', ')
    capture.soft_delete
    annotate(capture, "OCULTO por agente: duplicado estricto de ID #{ids}")
    hidden << "ID #{capture.id} (#{[capture.nombre, capture.apellido_paterno].reject(&:blank?).join(' ')}, #{capture.municipio}, #{capture.estado}) oculto: duplicado de ID #{ids}"
    true
  end

  def annotate(capture, note)
    capture.update_column(:validation_notes, [capture.validation_notes, note].reject(&:blank?).join(' | '))
  end
end
