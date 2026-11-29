class CreateCliProviders < ActiveRecord::Migration[8.1]
  def change
    create_table :cli_providers do |t|
      t.string :key
      t.string :name
      t.string :command
      t.boolean :enabled

      t.timestamps
    end
    add_index :cli_providers, :key
  end
end
