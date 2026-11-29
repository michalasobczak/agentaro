class CreateProjects < ActiveRecord::Migration[8.1]
  def change
    create_table :projects do |t|
      t.references :group, null: false, foreign_key: true
      t.string :name
      t.string :working_dir
      t.text :shared_instructions
      t.json :allowed_providers

      t.timestamps
    end
  end
end
