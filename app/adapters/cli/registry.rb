module Cli
  # Mapuje klucz CliProvider na klase adaptera. Nowe CLI = nowy wpis tutaj.
  class Registry
    ADAPTERS = { "claude_code" => ClaudeCode }.freeze

    def self.build(provider)
      klass = ADAPTERS.fetch(provider.key) { raise Base::Error, "brak adaptera dla #{provider.key}" }
      klass.new(command: provider.command)
    end
  end
end
