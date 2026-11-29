module Cli
  # Maps a CliProvider key to an adapter class. New CLI = new entry here (SPEC 006 G6).
  class Registry
    ADAPTERS = { "claude_code" => ClaudeCode, "opencode" => OpenCode, "codex" => Codex }.freeze

    def self.adapter_class(key)
      ADAPTERS.fetch(key) { raise Base::Error, "no adapter for #{key}" }
    end

    def self.build(provider)
      adapter_class(provider.key).new(command: provider.command)
    end
  end
end
