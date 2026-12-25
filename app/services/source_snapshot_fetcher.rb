require "net/http"
require "uri"
require "digest"

class SourceSnapshotFetcher
  USER_AGENT = "Mozilla/5.0 (compatible; LantiaBot/1.0)"

  def self.fix_mojibake_cp1252(s)
    return s unless s.is_a?(String)
    return s unless (s.include?("Ã") || s.include?("â€") || s.include?("Â"))
    s.encode("Windows-1252").force_encoding("UTF-8").encode("UTF-8", invalid: :replace, undef: :replace, replace: "�")
  rescue
    s
  end

  def self.call!(source, expected_terms: [])
    return if source.url.blank?

    pdf_before = source.pdf_snapshot.attached?

    uri = build_http_uri(source.url)
    unless uri
      source.fetched_at = Time.current
      source.backup_checked_at = Time.current
      source.fetch_error = "INVALID_URL"

      if source.raw_html.blank? && !source.pdf_snapshot.attached?
        source.backup_status = "error"
      else
        source.backup_status = "ok"
        source.fetch_error = nil
      end

      source.save!(validate: false)
      return
    end

    res = fetch(uri)

    source.fetch_status = res.code.to_i
    source.fetched_at   = Time.current
    source.final_url    = uri.to_s

    # Una respuesta que no sea 2xx (p. ej. 404 "Página no encontrada") no es un respaldo válido
    unless res.code.to_i.between?(200, 299)
      source.backup_checked_at = Time.current
      source.fetch_error = "HTTP_#{res.code.to_i}"
      source.backup_status = "error" unless source.pdf_snapshot.attached? || source.raw_html.present?
      source.save!(validate: false)
      return
    end

    content_type = res["content-type"].to_s.downcase

    captured_html = false
    pdf_present   = pdf_before

    if content_type.include?("application/pdf")
      pdf_present = attach_pdf(source, res.body)
    elsif content_type.include?("text/html")
      captured_html = capture_html_if_valid(source, res.body, expected_terms: expected_terms)
    else
      # Leave as-is; we'll only mark an error below if we ended up with no snapshot.
    end

    source.backup_checked_at = Time.current

    if captured_html || pdf_present
      source.backup_status = "ok"
      source.fetch_error = nil
    else
      source.backup_status = "error"
      source.fetch_error ||= "NO_SNAPSHOT"
    end

    source.save!
  rescue => e
    source.fetched_at  = Time.current
    source.backup_checked_at = Time.current

    # Only mark as an error if we still have no snapshot at all.
    if source.raw_html.blank? && !source.pdf_snapshot.attached?
      source.backup_status = "error"
      source.fetch_error = "#{e.class}: #{e.message}"
    end

    source.save!(validate: false)
  end

  private

  def self.build_http_uri(link)
    s = link.to_s.strip.sub(/#.*\z/m, "") # ADAPTADO: el fragmento (#ver_nota) no va al servidor; escape lo volvía %23 → 404
    return nil if s.blank?

    escaped = URI::DEFAULT_PARSER.escape(s)
    uri = URI.parse(escaped)

    return nil unless uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)
    uri
  rescue URI::InvalidURIError
    nil
  end

  def self.fetch(uri, limit = 5)
    raise "Too many redirects" if limit == 0

    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = uri.scheme == "https"
    http.open_timeout = 10
    http.read_timeout = 20

    req = Net::HTTP::Get.new(uri.request_uri)
    req["User-Agent"] = USER_AGENT
    req["Accept"] = "*/*"

    res = http.request(req)

    if res.is_a?(Net::HTTPRedirection) && res["location"]
      new_uri = URI.parse(res["location"])
      new_uri = uri + res["location"] if new_uri.relative?
      return fetch(new_uri, limit - 1)
    end

    res
  end

  def self.attach_pdf(source, body)
    # If we already have a PDF snapshot, we treat that as a successful backup.
    return true if source.pdf_snapshot.attached?

    source.pdf_snapshot.attach(
      io: StringIO.new(body),
      filename: "snapshot_source_#{source.id}.pdf",
      content_type: "application/pdf"
    )

    source.content_sha256 = Digest::SHA256.hexdigest(body.to_s) # NUEVO
    source.backup_source  = "pdf"
    source.backup_status  = "ok"
    source.backup_version = 1
    source.fetch_error    = nil
    true
  end

  def self.capture_html_if_valid(source, body, expected_terms: [])
    raw_html, text = extract_html_and_text(body)

    error_code = validation_error_for(source, text, expected_terms: expected_terms)

    if error_code.present?
      source.fetch_error = error_code
      return false
    end

    source.raw_html     = raw_html
    source.plain_text   = text
    source.content_sha256 = Digest::SHA256.hexdigest(text.to_s) # NUEVO
    source.fetch_error  = nil

    source.backup_source  = "html"
    source.backup_status  = "ok"
    source.backup_version = 1
    true
  end

  def self.extract_html_and_text(body)
    html = body.to_s.dup.force_encoding(Encoding::BINARY)
    doc = Nokogiri::HTML(html)
    doc.search("script, style, noscript").remove

    text = doc.text.gsub(/\s+/, " ").strip
    text = text.gsub(/\{\{.*?\}\}/, "").gsub(/\s+/, " ").strip
    text = fix_mojibake_cp1252(text)
    text = text.encode("UTF-8", invalid: :replace, undef: :replace, replace: "�")

    [doc.to_html, text]
  end

  # ADAPTADO: sin members; valida bloqueo, longitud y, si se pasan, términos esperados
  def self.validation_error_for(source, text, expected_terms: [])
    down = normalize(text)

    if down.include?("request could not be satisfied") || down.include?("access denied") || down.include?("forbidden")
      return "FETCH_BLOCKED"
    end

    return "TEXT_TOO_SHORT" if down.length < 800

    terms = expected_terms.map { |t| normalize(t) }.reject(&:blank?)
    return "NO_TERM_MATCH" if terms.any? && terms.none? { |t| down.include?(t) }

    nil
  end

  def self.normalize(str)
    str.to_s.downcase.unicode_normalize(:nfd).gsub(/\p{Mn}/, "")
  end
end