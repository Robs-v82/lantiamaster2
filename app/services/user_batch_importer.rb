# frozen_string_literal: true
require 'csv'
require 'securerandom'

# Alta masiva de usuarios desde CSV.
#
# Columnas esperadas (encabezados, sin importar mayúsculas):
#   firstname, lastname1, lastname2, correo, password
#
# Por cada fila:
#   - Crea el Member (con la organización elegida).
#   - Crea el User con membership_type 4, correo ya validado (email_verified_at)
#     y la contraseña del CSV (si viene vacía, se genera una).
#   - Crea la Subscription (plan 4, activa) con la fecha de vigencia elegida.
#   - Deja en #pending_emails el usuario y su contraseña. El envío de los correos
#     lo hace UserActivationEmailJob, con pausa entre correos.
#
# Las filas inválidas o duplicadas se reportan y no detienen el resto.
class UserBatchImporter
  Result = Struct.new(:line, :mail, :status, :message, keyword_init: true)

  PLAN_ID = 4
  MEMBERSHIP_TYPE = 4

  # Pares [user_id, contraseña] de los usuarios creados que aún no reciben su correo.
  attr_reader :pending_emails

  def initialize(csv_text:, organization_id:, expires_on:)
    @csv_text = csv_text.to_s
    @organization_id = organization_id
    @expires_on = expires_on
    @pending_emails = []
  end

  def call
    rows = CSV.parse(@csv_text, headers: true, header_converters: ->(h) { h.to_s.strip.downcase.delete("﻿") })
    rows.each_with_index.map { |row, i| process_row(row, i + 2) } # +2: encabezado y base 1
  rescue CSV::MalformedCSVError => e
    [Result.new(line: 0, mail: nil, status: :error, message: "CSV inválido: #{e.message}")]
  end

  private

  def process_row(row, line)
    mail = row['correo'].to_s.strip.downcase
    firstname = row['firstname'].to_s.strip
    return result(line, mail, :error, 'Correo vacío') if mail.blank?
    return result(line, mail, :error, 'Nombre vacío') if firstname.blank?
    return result(line, mail, :skipped, 'Ya existe un usuario con este correo') if User.where('LOWER(mail) = ?', mail).exists?

    password = row['password'].to_s.strip
    generated = password.blank?
    password = generate_password if generated
    unless password.match?(User::VALID_PASSWORD_REGEX)
      return result(line, mail, :error, 'La contraseña no cumple los requisitos (mínimo 7 caracteres, con mayúscula, minúscula y número)')
    end

    user = nil
    ActiveRecord::Base.transaction do
      member = Member.create!(
        firstname: firstname,
        lastname1: row['lastname1'].to_s.strip.presence,
        lastname2: row['lastname2'].to_s.strip.presence,
        organization_id: @organization_id
      )

      user = User.new(mail: mail, member: member, membership_type: MEMBERSHIP_TYPE)
      user.password = password
      user.password_confirmation = password
      user.save!
      user.mark_email_verified!

      Subscription.create!(
        user: user,
        plan_id: PLAN_ID,
        current_period_end: @expires_on.end_of_day,
        status: 'active'
      )
    end

    @pending_emails << [user.id, password]
    result(line, mail, :ok, generated ? 'Creado (contraseña generada, correo en cola)' : 'Creado (correo en cola)')
  rescue ActiveRecord::RecordInvalid => e
    result(line, mail, :error, e.record.errors.full_messages.join(', '))
  end

  def generate_password
    "#{SecureRandom.urlsafe_base64(9)}Aa1"
  end

  def result(line, mail, status, message)
    Result.new(line: line, mail: mail, status: status, message: message)
  end
end
