class CreateAgentRunsAndFeedbacks < ActiveRecord::Migration[6.0]
  def change
    create_table :agent_runs do |t|
      t.datetime :started_at, null: false
      t.datetime :finished_at
      t.string   :status, default: 'running'
      t.integer  :queries_run, default: 0
      t.integer  :articles_found, default: 0
      t.integer  :articles_processed, default: 0
      t.integer  :rows_saved, default: 0
      t.integer  :claude_calls, default: 0
      t.boolean  :dry_run, default: false
      t.text     :report
      t.timestamps
    end
    add_index :agent_runs, :started_at

    create_table :agent_feedbacks do |t|
      t.text     :body, null: false
      t.string   :category, default: 'observacion'
      t.bigint   :detention_capture_id
      t.string   :status, default: 'activa'
      t.integer  :applied_count, default: 0
      t.timestamps
    end
    add_index :agent_feedbacks, :status
  end
end
