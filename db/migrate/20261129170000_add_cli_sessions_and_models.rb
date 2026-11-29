# SPEC 006: one CLI session per (conversation, CLI), model per conversation, author per answer.
class AddCliSessionsAndModels < ActiveRecord::Migration[8.1]
  def up
    create_table :cli_sessions do |t|
      t.references :conversation, null: false, foreign_key: true
      t.string :provider_key, null: false
      t.string :session_id
      t.integer :last_seen_message_id
      t.timestamps
    end
    add_index :cli_sessions, [:conversation_id, :provider_key], unique: true

    add_column :conversations, :model, :string
    add_column :messages, :model, :string
    add_column :cli_providers, :default_model, :string

    # Existing Claude sessions: the CLI has seen the whole conversation so far.
    select_rows("SELECT id, provider_key, cli_session_id FROM conversations WHERE cli_session_id IS NOT NULL").each do |id, key, sid|
      last = select_value("SELECT MAX(id) FROM messages WHERE conversation_id = #{id.to_i}")
      execute <<~SQL
        INSERT INTO cli_sessions (conversation_id, provider_key, session_id, last_seen_message_id, created_at, updated_at)
        VALUES (#{id.to_i}, #{quote(key)}, #{quote(sid)}, #{last ? last.to_i : 'NULL'}, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
      SQL
    end
    # Existing answers were all written by the conversation's CLI.
    execute <<~SQL
      UPDATE messages SET provider = (SELECT provider_key FROM conversations WHERE conversations.id = messages.conversation_id)
      WHERE role = 'assistant' AND provider IS NULL
    SQL
    remove_column :conversations, :cli_session_id

    # OpenCode provider (owner's default model, SPEC 006 decision 1).
    unless select_value("SELECT 1 FROM cli_providers WHERE key = 'opencode'")
      execute <<~SQL
        INSERT INTO cli_providers (key, name, command, enabled, default_model, created_at, updated_at)
        VALUES ('opencode', 'OpenCode', 'opencode', 1, 'opencode-go/deepseek-v4.1-flash', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
      SQL
    end
  end

  def down
    add_column :conversations, :cli_session_id, :string
    select_rows("SELECT conversation_id, session_id FROM cli_sessions WHERE provider_key = 'claude_code'").each do |cid, sid|
      execute "UPDATE conversations SET cli_session_id = #{quote(sid)} WHERE id = #{cid.to_i}"
    end
    execute "DELETE FROM cli_providers WHERE key = 'opencode'"
    remove_column :cli_providers, :default_model
    remove_column :messages, :model
    remove_column :conversations, :model
    drop_table :cli_sessions
  end
end
