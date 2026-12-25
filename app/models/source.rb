class Source < ApplicationRecord
  belongs_to :member, optional: true
  has_and_belongs_to_many :events
  has_one_attached :pdf_snapshot   # NUEVO (igual que Hit)
end
