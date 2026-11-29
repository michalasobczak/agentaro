module Cli
  # Wspolny kontrakt dla wszystkich adapterow CLI (spec 001, G4 / S1).
  #
  # Adapter uruchamia proces CLI i tlumaczy jego natywne zdarzenia na
  # znormalizowane Cli::Base::Event. Adapter NIGDY nie zapisuje do bazy.
  class Base
    class Error < StandardError; end

    # type: :text | :tool_call | :tool_result | :done
    Event = Struct.new(:type, :text, :call_id, :name, :arguments, :status, keyword_init: true)

    attr_reader :command, :timeout

    def initialize(command:, timeout: 300)
      @command = command
      @timeout = timeout
    end

    # Uruchamia CLI z prompt w katalogu cwd i yielduje Event-y w kolejnosci.
    # Rzuca Cli::Base::Error przy bledzie procesu lub timeoucie.
    def stream(prompt:, cwd:, &block)
      raise NotImplementedError, "#{self.class} musi zaimplementowac #stream"
    end
  end
end
