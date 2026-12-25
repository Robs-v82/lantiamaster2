# lib/tasks/sources_victims.rake
require "csv"

namespace :sources do
  desc "Liga links de un CSV BNE a killings existentes (legacy_id + mes). Uso: rake 'sources:link_victims[ruta.csv,2026_10]'"
  task :link_victims, [:csv, :month] => :environment do |_, args|
    linkArr = (1..10).map { |x| "Link #{x}" }          # igual que load_victims
    month = Month.where(name: args[:month]).last
    abort "Mes no encontrado: #{args[:month]}" if month.nil?

    linked = 0
    missing = 0

    CSV.foreach(args[:csv], headers: true, encoding: "bom|utf-8") do |row|
      killing = Killing.joins(:event).where(legacy_id: row["ID"], events: { month_id: month.id }).last
      if killing.nil?
        missing += 1
        next
      end
      event = killing.event

      # Bloque copiado del comentado en load_victims
      linkArr.each { |x|
        next if row[x].blank?
        url = row[x].strip
        next unless url.start_with?("http")
        mySource = Source.where(url: url).last || Source.create(url: url)
        unless event.sources.include?(mySource)
          event.sources << mySource
          linked += 1
        end
      }
    end

    puts "Links ligados: #{linked} | filas sin killing: #{missing}"
  end

  desc "Respalda N sources ligados a killings sin respaldo (default 50)"
  task :snapshot_victims, [:n] => :environment do |_, args|
    n = (args[:n].presence || 50).to_i

    scope = Source.joins(events: :killing).where(backup_status: nil).distinct.order(id: :desc).limit(n).to_a

    puts "Processing #{scope.size} sources..."

    ok = 0
    not_ok = 0
    exceptions = 0

    scope.each_with_index do |source, i|
      begin
        terms = source.events.flat_map { |e| e.killing ? e.killing.victims.pluck(:lastname1) : [] }
                       .compact.map(&:strip).reject { |t| t.length < 3 || t =~ /\An\/?d\z/i }

        SourceSnapshotFetcher.call!(source, expected_terms: terms)
        source.reload

        if source.backup_status == "ok"
          ok += 1
        else
          not_ok += 1
          puts "NOT_OK source_id=#{source.id} fetch_status=#{source.fetch_status.inspect} fetch_error=#{source.fetch_error.inspect} #{source.url}"
        end
      rescue => e
        exceptions += 1
        puts "EXCEPTION source_id=#{source.id} #{e.class}: #{e.message}"
      end
      sleep 0.8
    end

    puts "Done."
    puts "OK: #{ok}"
    puts "NOT_OK: #{not_ok}"
    puts "EXCEPTIONS: #{exceptions}"
  end
end
