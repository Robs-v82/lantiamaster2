# frozen_string_literal: true

# Avance de un lote de correos de activación (alta masiva), para mostrarlo en pantalla.
# Usa su propio almacén en tmp/, independiente de config.cache_store, para que funcione
# en cualquier entorno y entre procesos del mismo servidor.
class UserActivationProgress
  STORE = ActiveSupport::Cache::FileStore.new(Rails.root.join('tmp', 'user_activation_progress'))
  TTL = 1.day

  def self.start(batch_id, total)
    write(batch_id, { total: total, sent: 0, failed: 0, done: total.zero? })
  end

  def self.read(batch_id)
    STORE.read(key(batch_id))
  end

  # Incrementa :sent o :failed y marca el lote como terminado cuando ya no quedan pendientes.
  def self.record(batch_id, outcome)
    data = read(batch_id)
    return if data.nil?

    data[outcome] += 1
    data[:done] = (data[:sent] + data[:failed]) >= data[:total]
    write(batch_id, data)
  end

  def self.write(batch_id, data)
    STORE.write(key(batch_id), data, expires_in: TTL)
  end

  def self.key(batch_id)
    "batch:#{batch_id}"
  end
end
