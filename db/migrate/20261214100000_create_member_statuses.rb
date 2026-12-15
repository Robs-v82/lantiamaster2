class CreateMemberStatuses < ActiveRecord::Migration[6.0]
  def change
    create_table :member_statuses do |t|
      t.references :member, null: false, foreign_key: true
      t.references :hit, null: false, foreign_key: true
      t.string :situation, null: false
      t.date :occurred_on
      t.text :notes

      t.timestamps
    end
    add_index :member_statuses, [:member_id, :hit_id, :situation], unique: true, name: "index_member_statuses_uniqueness"
  end
end
