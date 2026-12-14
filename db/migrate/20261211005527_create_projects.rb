class CreateProjects < ActiveRecord::Migration[8.1]
  def change
    create_table :projects do |t|
      t.string :name, null: false
      t.text :description
      t.string :status, null: false, default: "active"
      t.references :organization, null: false, foreign_key: true
      t.datetime :deleted_at

      t.timestamps
    end

    add_index :projects, :status
    add_index :projects, :deleted_at
  end
end
