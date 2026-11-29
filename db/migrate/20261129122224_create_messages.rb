class CreateMessages < ActiveRecord::Migration[8.1]
  def change
    create_table :messages do |t|
      t.references :conversation, null: false, foreign_key: true
      t.string :role
      t.string :author
      t.text :content
      t.string :provider

      t.timestamps
    end
  end
end
