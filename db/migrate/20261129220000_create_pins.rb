class CreatePins < ActiveRecord::Migration[8.1]
  def change
    create_table :pins do |t|
      t.references :conversation, null: false, foreign_key: true
      t.references :message, foreign_key: { on_delete: :nullify } # snapshot outlives the message
      t.integer :block_index, null: false
      t.text :content, null: false   # markdown (or plain text) of the block when pinned
      t.string :format, null: false, default: "markdown" # markdown | text
      t.string :source, null: false, default: "" # "#123 · Claude Code" when pinned
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :pins, %i[message_id block_index], unique: true
  end
end
