class Curp < ApplicationRecord
  belongs_to :member

  validates :curp, presence: true, format: { with: /\A[A-Z]{4}\d{6}[HM][A-Z]{2}[A-Z]{3}[A-Z0-9]\d\z/, message: "no tiene formato de CURP" }
  validates :member_id, uniqueness: true

  # Texto con altas y bajas: primera letra en mayúscula, el resto en minúscula.
  # Conserva un código numérico inicial (p. ej. "25 SINALOA" -> "25 Sinaloa").
  def self.formato(valor)
    valor.to_s.downcase.sub(/\A(\d+\s+)?(\p{L})/) { "#{$1}#{$2.upcase}" }
  end

  # Filas de la CURP para el PDF (sin nombre ni apellidos, que ya van arriba; sin sexo, que va como género del member)
  def filas_pdf
    [
      ["CURP:", curp],
      ["Nacionalidad:", Curp.formato(nacionalidad)],
      ["Entidad de nacimiento:", Curp.formato(entidad_nacimiento)],
      ["Documento probatorio:", Curp.formato(documento_probatorio)],
      ["Año de registro:", anio_registro.to_s],
      ["Número de acta:", numero_acta.to_s],
      ["Entidad de registro:", Curp.formato(entidad_registro)],
      ["Municipio de registro:", Curp.formato(municipio_registro)]
    ]
  end
end
