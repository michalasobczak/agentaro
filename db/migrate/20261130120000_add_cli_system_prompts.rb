class AddCliSystemPrompts < ActiveRecord::Migration[8.1]
  def change
    add_column :cli_providers, :system_prompt, :text            # SPEC 013 G1: global per CLI
    add_column :projects, :cli_prompts, :json, default: {}, null: false # G2: { provider_key => text }
    add_column :cli_sessions, :instructions_digest, :string     # G5: combined prompt the session last got
  end
end
