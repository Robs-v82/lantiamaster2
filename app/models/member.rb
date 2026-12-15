class Member < ApplicationRecord
	belongs_to :organization, optional: true
	belongs_to :criminal_link, class_name: 'Organization', optional: true
	belongs_to :role, optional: true
	belongs_to :detention, optional: true
	has_many :accounts
	has_many :sources
	has_many :queries
	has_one :user
	serialize :alias, Array
	has_one_attached :avatar
	has_and_belongs_to_many :hits
	has_and_belongs_to_many :notes
	has_many :relationships_as_a, class_name: 'MemberRelationship', foreign_key: :member_a_id, dependent: :destroy
	has_many :related_as_a, through: :relationships_as_a, source: :member_b
	has_many :relationships_as_b, class_name: 'MemberRelationship', foreign_key: :member_b_id, dependent: :destroy
	has_many :related_as_b, through: :relationships_as_b, source: :member_a
	has_many :fake_identities, dependent: :destroy
	has_many :titles, dependent: :destroy
	has_one :curp, dependent: :destroy
	has_many :member_statuses, dependent: :destroy

	# Estatus: actividad (activo/inactivo) y situación (liberado, detenido, etc.)
	ACTIVITIES = %w[activo inactivo].freeze
	SITUATIONS = %w[liberado en_libertad detenido extraditado expulsado abatido fallecido].freeze
	validates :activity, inclusion: { in: ACTIVITIES }, allow_nil: true
	validates :situation, inclusion: { in: SITUATIONS }, allow_nil: true

	# Género para mostrar: Masculino / Femenino; cualquier otro valor se muestra como "Sin especificar"
	def genero_texto
	  case gender.to_s.strip.upcase
	  when "MASCULINO" then "Masculino"
	  when "FEMENINO" then "Femenino"
	  else "Sin especificar"
	  end
	end
	has_many :appointments, dependent: :destroy
	# Conveniencia para “nombramientos vigentes hoy”
	def current_appointments(date: Date.current)
	appointments.at(date).includes(:role, :organization, :county)
	end

	scope :with_more_than_hits, ->(n) {
    	joins(:hits).group("members.id").having("COUNT(hits.id) > ?", n)
  	}

	def all_relationships
	MemberRelationship.where("member_a_id = ? OR member_b_id = ?", id, id)
	end

	def fullname
	  [firstname, lastname1, lastname2].compact.join(" ").strip
	end

	# Años de nacimiento implicados por la edad mencionada en la nota (age_mentioned a la fecha age_reference_date).
	# Una edad a una fecha dada implica nacer entre (fecha - (edad+1) años, +1 día) y (fecha - edad años).
	def birth_year_range
	  return nil if birthday.present? || age_mentioned.blank? || age_reference_date.blank?
	  latest   = age_reference_date - age_mentioned.years
	  earliest = age_reference_date - (age_mentioned + 1).years + 1.day
	  earliest.year == latest.year ? [earliest.year] : [earliest.year, latest.year]
	end

	# Texto para la ficha: fecha exacta si existe; si no, el rango de años derivado de la edad.
	def birth_text
	  return birthday.strftime("%d/%m/%Y") if birthday.present?
	  years = birth_year_range
	  return nil if years.nil?
	  years.size == 1 ? years.first.to_s : "entre #{years.first} y #{years.last}"
	end

	def relationships_with_roles
	all_relationships.map do |rel|
	  if rel.member_a_id == id
	    { other: rel.member_b, my_role: rel.role_a, their_role: rel.role_b }
	  else
	    { other: rel.member_a, my_role: rel.role_b, their_role: rel.role_a }
	  end
	end
	end
end
