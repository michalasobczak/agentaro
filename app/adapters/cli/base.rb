module Cli
  # Wspolny kontrakt dla wszystkich adapterow CLI (SPEC 001 G4, SPEC 002, SPEC 004).
  #
  # Adapter uruchamia proces CLI i tlumaczy jego natywne zdarzenia na
  # znormalizowane Cli::Base::Event. Adapter NIGDY nie zapisuje do bazy.
  class Base
    class Error < StandardError; end

    # type:
    #   :text_delta  - fragment tekstu w trakcie generowania (tylko podglad)
    #   :text        - kompletny blok tekstu (zrodlo prawdy)
    #   :tool_call   - wywolanie narzedzia (call_id, name, arguments)
    #   :tool_result - wynik narzedzia (call_id, text, status ok|error)
    #   :tool_denied - narzedzie odrzucone przez uprawnienia CLI (call_id)
    #   :done        - koniec tury (status ok|error)
    Event = Struct.new(:type, :text, :call_id, :name, :arguments, :status, keyword_init: true)

    attr_reader :command, :timeout

    def initialize(command:, timeout: 600)
      @command = command
      @timeout = timeout
    end

    # Uruchamia CLI i yielduje Event-y w kolejnosci.
    #
    # prompt          - tresc nowej wiadomosci (przekazywana przez stdin, nie argv)
    # cwd             - katalog roboczy projektu
    # session_id      - identyfikator sesji CLI (nil = bez sesji)
    # resume          - true: kontynuuj istniejaca sesje, false: zacznij nowa o tym id
    # permission_mode - tryb uprawnien narzedzi
    # system_prompt   - dodatkowe instrukcje projektu
    # on_spawn        - wywolywane z pid procesu CLI zaraz po jego uruchomieniu (przerwanie, SPEC 004)
    #
    # Rzuca Cli::Base::Error przy bledzie procesu, bledzie CLI lub timeoucie.
    def stream(prompt:, cwd:, session_id: nil, resume: false, permission_mode: nil, system_prompt: nil,
               on_spawn: nil, &block)
      raise NotImplementedError, "#{self.class} musi zaimplementowac #stream"
    end
  end
end
