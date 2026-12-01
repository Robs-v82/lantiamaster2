class AgentRun < ApplicationRecord
  scope :recent, -> { order(started_at: :desc) }
end
