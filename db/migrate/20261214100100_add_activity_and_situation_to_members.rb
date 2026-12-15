class AddActivityAndSituationToMembers < ActiveRecord::Migration[6.0]
  def change
    add_column :members, :activity, :string
    add_column :members, :situation, :string
    add_column :members, :situation_changed_at, :date
    add_index :members, :activity
    add_index :members, :situation
  end
end
