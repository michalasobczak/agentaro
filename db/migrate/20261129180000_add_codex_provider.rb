# SPEC 007: Codex provider. The binary is taken from PATH, else from the ChatGPT app;
# the record is disabled when neither exists (decision 1). No default model: Codex uses
# its own config until a model is chosen (decision 2).
class AddCodexProvider < ActiveRecord::Migration[8.1]
  def up
    return if select_value("SELECT 1 FROM cli_providers WHERE key = 'codex'")
    command = Cli::Codex.detect_command
    execute <<~SQL
      INSERT INTO cli_providers (key, name, command, enabled, default_model, created_at, updated_at)
      VALUES ('codex', 'Codex', #{quote(command || 'codex')}, #{command ? 1 : 0}, NULL, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
    SQL
  end

  def down
    execute "DELETE FROM cli_providers WHERE key = 'codex'"
  end
end
