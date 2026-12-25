class AddSnapshotFieldsToSources < ActiveRecord::Migration[6.0]
  def change
    add_column :sources, :fetch_status, :integer
    add_column :sources, :fetched_at, :datetime
    add_column :sources, :final_url, :text
    add_column :sources, :raw_html, :text
    add_column :sources, :plain_text, :text
    add_column :sources, :fetch_error, :text
    add_column :sources, :backup_status, :string
    add_column :sources, :backup_source, :string
    add_column :sources, :backup_version, :integer
    add_column :sources, :backup_checked_at, :datetime
    change_column_default :sources, :backup_version, 0
    # NUEVO: huella del contenido respaldado (evidencia de no alteración)
    add_column :sources, :content_sha256, :string
  end
end
