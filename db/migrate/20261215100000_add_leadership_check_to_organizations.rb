class AddLeadershipCheckToOrganizations < ActiveRecord::Migration[6.0]
  # Cárteles = organizaciones del sector SCIAN 98 ("Crimen organizado"), vía divisions_organizations.
  # leadership_check: nil = no es cártel; false = cártel sin validar; true = liderazgo validado.
  def up
    add_column :organizations, :leadership_check, :boolean

    execute <<~SQL
      UPDATE organizations
      SET leadership_check = FALSE
      WHERE id IN (
        SELECT do_.organization_id
        FROM divisions_organizations do_
        INNER JOIN divisions d ON d.id = do_.division_id
        INNER JOIN sectors s ON s.id = d.sector_id
        WHERE s.scian2 = 98
      )
    SQL
  end

  def down
    remove_column :organizations, :leadership_check
  end
end
