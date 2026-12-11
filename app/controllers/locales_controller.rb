class LocalesController < ApplicationController
  skip_before_action :require_login

  # Guarda el idioma elegido en sesión y regresa a la página anterior
  def change
    locale = params[:locale].to_s
    if I18n.available_locales.map(&:to_s).include?(locale)
      session[:locale] = locale
    end
    redirect_back fallback_location: root_path
  end
end
