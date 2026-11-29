module Cli
  # Shared contract for all CLI adapters (SPEC 001 G4, SPEC 002, SPEC 004).
  #
  # An adapter runs the CLI process and translates its native events into
  # normalized Cli::Base::Event objects. An adapter NEVER writes to the database.
  class Base
    class Error < StandardError; end

    # type:
    #   :text_delta  - text fragment while generating (preview only)
    #   :text        - complete text block (source of truth)
    #   :tool_call   - tool invocation (call_id, name, arguments)
    #   :tool_result - tool result (call_id, text, status ok|error)
    #   :tool_denied - tool denied by the CLI permission mode (call_id)
    #   :done        - end of turn (status ok|error)
    Event = Struct.new(:type, :text, :call_id, :name, :arguments, :status, keyword_init: true)

    attr_reader :command, :timeout

    def initialize(command:, timeout: 600)
      @command = command
      @timeout = timeout
    end

    # Runs the CLI and yields Events in order.
    #
    # prompt          - the new message (sent via stdin, never argv)
    # cwd             - project working directory
    # session_id      - CLI session id (nil = no session)
    # resume          - true: continue an existing session, false: start a new one with this id
    # permission_mode - tool permission mode
    # system_prompt   - additional project instructions
    # on_spawn        - called with the CLI process pid right after it starts (stopping, SPEC 004)
    #
    # Raises Cli::Base::Error on process error, CLI error or timeout.
    def stream(prompt:, cwd:, session_id: nil, resume: false, permission_mode: nil, system_prompt: nil,
               on_spawn: nil, &block)
      raise NotImplementedError, "#{self.class} must implement #stream"
    end
  end
end
