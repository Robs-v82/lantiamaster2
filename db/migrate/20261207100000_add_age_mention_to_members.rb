class AddAgeMentionToMembers < ActiveRecord::Migration[6.0]
  def change
    add_column :members, :age_mentioned, :integer
    add_column :members, :age_reference_date, :date
    add_reference :members, :age_source_hit, foreign_key: { to_table: :hits }, index: true
  end
end
