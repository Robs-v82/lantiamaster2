class MemberStatus < ApplicationRecord
  belongs_to :member
  belongs_to :hit

  validates :situation, presence: true, inclusion: { in: Member::SITUATIONS }
  validates :hit_id, uniqueness: { scope: [:member_id, :situation] }
  # "En libertad" es el estado normal: no es un evento, así que no lleva fecha
  validates :occurred_on, presence: true, unless: -> { situation == "en_libertad" }

  after_save :link_hit_to_member
  after_save :sync_member_situation
  after_destroy :sync_member_situation

  private

  # El hit que respalda el estatus también queda como hit del member
  def link_hit_to_member
    member.hits << hit unless member.hits.exists?(hit.id)
  end

  # La situación vigente del member es la del registro más reciente
  def sync_member_situation
    latest = member.member_statuses.reload.order(Arel.sql("occurred_on DESC NULLS LAST, id DESC")).first
    member.update_columns(situation: latest&.situation, situation_changed_at: latest&.occurred_on)
  end
end
