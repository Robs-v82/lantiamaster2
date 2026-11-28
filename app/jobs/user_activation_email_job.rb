# frozen_string_literal: true

# Envía en serie el correo de cuenta activa a los usuarios creados por el alta masiva.
# Mismo esquema que ReportDispatchJob: envío uno por uno, con pausa entre correos
# para evitar el bloqueo "Too many login attempts" de Gmail SMTP.
class UserActivationEmailJob < ApplicationJob
  queue_as :default

  EMAIL_DELAY_SECONDS = 10

  # pairs: [[user_id, contraseña], ...]
  # batch_id (opcional): identificador para el contador en pantalla (UserActivationProgress)
  def perform(pairs, expires_on, batch_id = nil)
    sent = 0
    failed = []

    pairs.each do |user_id, password|
      user = User.find_by(id: user_id)
      if user.nil?
        UserActivationProgress.record(batch_id, :failed) if batch_id
        next
      end

      begin
        UserMailer.account_activated(user, password, expires_on).deliver_now
        sent += 1
        UserActivationProgress.record(batch_id, :sent) if batch_id
      rescue => e
        failed << user.mail
        Rails.logger.warn("[UserActivationEmailJob] Error enviando a #{user.mail}: #{e.class} - #{e.message}")
        UserActivationProgress.record(batch_id, :failed) if batch_id
      end

      sleep(EMAIL_DELAY_SECONDS)
    end

    Rails.logger.info("[UserActivationEmailJob] Enviados #{sent} de #{pairs.size} correos de activación (fallidos: #{failed.size})")
    failed
  end
end
