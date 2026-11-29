class CreateToolCalls < ActiveRecord::Migration[8.1]
  def change
    create_table :tool_calls do |t|
      t.references :message, null: false, foreign_key: true
      t.string :name
      t.json :arguments
      t.string :status
      t.text :result

      t.timestamps
    end
  end
end
