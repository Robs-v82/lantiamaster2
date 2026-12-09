class CreateCurps < ActiveRecord::Migration[6.0]
  def change
    create_table :curps do |t|
      t.references :member, null: false, foreign_key: true, index: { unique: true }
      t.string :curp, null: false, limit: 18
      t.string :nombres
      t.string :primer_apellido
      t.string :segundo_apellido
      t.string :sexo
      t.string :nacionalidad
      t.string :entidad_nacimiento
      t.string :documento_probatorio
      t.integer :anio_registro
      t.string :numero_acta
      t.string :entidad_registro
      t.string :municipio_registro

      t.timestamps
    end
  end
end
