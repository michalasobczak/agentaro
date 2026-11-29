class AddSessionAndPermissions < ActiveRecord::Migration[8.1]
  def change
    add_column :conversations, :cli_session_id, :string
    add_column :projects, :permission_mode, :string, null: false, default: "acceptEdits"
  end
end
