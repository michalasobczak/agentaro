class AddTurnFields < ActiveRecord::Migration[8.1]
  def change
    add_column :tool_calls, :call_id, :string
    add_index :tool_calls, :call_id
    add_column :conversations, :provider_key, :string
    add_column :messages, :status, :string, default: "ok", null: false
  end
end
