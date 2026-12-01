class AgentFeedback < ApplicationRecord
  STATUSES = %w[activa archivada].freeze
  CATEGORIES = %w[regla error observacion].freeze

  validates :body, presence: true
  validates :status, inclusion: { in: STATUSES }
  validates :category, inclusion: { in: CATEGORIES }

  scope :active, -> { where(status: "activa").order(:id) }
end
