class RemoveBirthdayAproxFromMembers < ActiveRecord::Migration[6.0]
  # Los casos aproximados (fecha 1 de enero + birthday_aprox) dejan de existir:
  # birthday queda solo para fechas exactas. Las edades se capturan en age_mentioned.
  def up
    execute "UPDATE members SET birthday = NULL WHERE birthday_aprox = TRUE"
    remove_column :members, :birthday_aprox
  end

  def down
    add_column :members, :birthday_aprox, :boolean, default: false
  end
end
