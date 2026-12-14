class CreateOrganizationSettings < ActiveRecord::Migration[8.1]
  def change
    create_table :organization_settings do |t|
      t.references :organization, null: false, foreign_key: true
      t.string :key, null: false
      t.text :value
      t.string :value_type, null: false, default: "string"
      t.datetime :deleted_at

      t.timestamps
    end

    add_index :organization_settings, [:organization_id, :key], unique: true
    add_index :organization_settings, :deleted_at
  end
end