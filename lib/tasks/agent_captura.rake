namespace :agent do
  desc "Captura diaria de detenciones con depuración (AGENT_MAX_ARTICLES=5 por defecto; DRY_RUN=1 no guarda)"
  task captura_diaria: :environment do
    max = ENV.fetch('AGENT_MAX_ARTICLES', 5)
    dry = ENV['DRY_RUN'].present?
    run = DetentionCaptureAgent.new(max_articles: max, dry_run: dry).call
    puts "[agent:captura_diaria] corrida #{run.id} #{run.status}: #{run.rows_saved} filas guardadas"
  end
end
