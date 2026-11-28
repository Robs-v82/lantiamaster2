class UserImportsController < ApplicationController
  before_action :require_admin!
  before_action :set_orgs

  def new
  end

  def create
    file = params[:csv]
    organization_id = params[:organization_id].presence
    expires_on = parse_date(params[:expires_on])

    if file.blank?
      flash.now[:alert] = 'Selecciona un archivo CSV.'
      return render :new, status: :unprocessable_entity
    end

    if organization_id.blank?
      flash.now[:alert] = 'Selecciona una organización.'
      return render :new, status: :unprocessable_entity
    end

    if expires_on.nil?
      flash.now[:alert] = 'Captura una fecha de vigencia válida.'
      return render :new, status: :unprocessable_entity
    end

    csv_text = File.read(file.tempfile.path, encoding: 'bom|utf-8')
    importer = UserBatchImporter.new(
      csv_text: csv_text,
      organization_id: organization_id,
      expires_on: expires_on
    )
    @results = importer.call

    # Los correos se envían en segundo plano, uno por uno y con pausa (ver UserActivationEmailJob).
    if importer.pending_emails.any?
      @batch_id = SecureRandom.hex(8)
      UserActivationProgress.start(@batch_id, importer.pending_emails.size)
      UserActivationEmailJob.perform_later(importer.pending_emails, expires_on, @batch_id)
      @queued_emails = importer.pending_emails.size
    end

    @summary = @results.group_by(&:status).transform_values(&:count)
    render :new
  end

  # Avance de un lote de correos (para el contador en pantalla)
  def progress
    data = UserActivationProgress.read(params[:batch_id].to_s)
    if data.nil?
      render json: { error: 'Lote no encontrado o expirado' }, status: :not_found
    else
      render json: data
    end
  end

  private

    def set_orgs
      @organizations = Organization.where.not(search_level: nil)
                                   .order(:name)
                                   .select(:id, :name)
    end

    def parse_date(raw)
      Date.parse(raw.to_s)
    rescue ArgumentError, TypeError
      nil
    end
end
