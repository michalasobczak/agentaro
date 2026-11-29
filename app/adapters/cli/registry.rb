module Cli
  # Maps a CliProvider key to an adapter class. New CLI = new entry here.
  class Registry
    ADAPTERS = { "claude_code" => ClaudeCode }.freeze

    def self.build(provider)
      klass = ADAPTERS.fetch(provider.key) { raise Base::Error, "no adapter for #{provider.key}" }
      klass.new(command: provider.command)
    end
  end
end
