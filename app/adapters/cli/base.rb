require "open3"
require "json"
require "timeout"

module Cli
  # Shared contract for all CLI adapters (SPEC 001 G4, SPEC 002, SPEC 004, SPEC 006).
  #
  # An adapter runs the CLI process and translates its native events into
  # normalized Cli::Base::Event objects. An adapter NEVER writes to the database.
  class Base
    class Error < StandardError; end

    # type:
    #   :session     - the CLI session id actually used (text = id)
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

    # Capabilities (SPEC 006): what the CLI can do, so callers and contract tests adapt.
    def self.streams_deltas? = false      # emits :text_delta while generating
    def self.reports_denials? = false     # emits :tool_denied
    def self.assigns_session_id? = false  # accepts an app-chosen session id for a new session
    def self.system_prompt_on_resume? = false # takes the system prompt also when resuming (SPEC 013)

    # Model suggestions for the switcher; [] = free text only.
    def self.models(_command) = []

    # Runs the CLI and yields Events in order.
    #
    # prompt          - the new message (sent via stdin, never argv)
    # cwd             - project working directory
    # session_id      - CLI session id: to resume (resume: true) or, when assigns_session_id?, to start
    # resume          - true: continue an existing session, false: start a new one
    # model           - model name/alias for this CLI (nil = CLI default)
    # permission_mode - project tool permission mode
    # system_prompt   - additional project instructions
    # on_spawn        - called with the CLI process pid right after it starts (stopping, SPEC 004)
    #
    # Raises Cli::Base::Error on process error, CLI error or timeout.
    def stream(prompt:, cwd:, session_id: nil, resume: false, model: nil, permission_mode: nil,
               system_prompt: nil, on_spawn: nil, &block)
      raise NotImplementedError, "#{self.class} must implement #stream"
    end

    private

    # A stderr line that means the turn has failed for good: returns the message to show, or nil.
    def fatal_stderr(_line) = nil

    # Spawns argv (no shell), writes the prompt to stdin and yields stdout lines.
    # Raises Error with the CLI's own message (@last_error) or stderr on failure.
    def run_process(argv, prompt:, cwd:, on_spawn:)
      @last_error = nil
      # Own process group: Stop signals reach the whole CLI, also when the command is a
      # wrapper script (e.g. the Codex launcher is a shell script - SPEC 009 E2E).
      # PWD as well as chdir: some CLIs (OpenCode) take the project directory from PWD, which
      # would otherwise be the Rails server's directory (seen in a channel in another project).
      Open3.popen3({ "PWD" => cwd.to_s }, *argv, chdir: cwd, pgroup: true) do |stdin, stdout, stderr, wait|
        # CLIs write UTF-8; do not depend on the server process locale.
        stdout.set_encoding(Encoding::UTF_8)
        stderr.set_encoding(Encoding::UTF_8)
        stdin.write(prompt.to_s.encode(Encoding::UTF_8))
        stdin.close
        pid = wait.pid
        @fatal = nil
        # stderr line by line: an adapter may recognise a fatal error there (fatal_stderr) for a
        # CLI that reports it only in its log and then hangs (OpenCode at a usage limit).
        err_reader = Thread.new do
          collected = +""
          stderr.each_line do |line|
            collected << line
            next if @fatal || !(message = fatal_stderr(line))
            @fatal = message
            Process.kill("TERM", -pid) rescue nil
          end
          collected
        end
        on_spawn&.call(pid)

        begin
          Timeout.timeout(timeout) do
            stdout.each_line { |line| yield line }
          end
        rescue Timeout::Error
          Process.kill("TERM", -pid) rescue nil
          raise Error, "timed out after #{timeout}s"
        end

        status = wait.value
        err = err_reader.value.to_s.strip
        raise Error, @fatal if @fatal
        if !status.success? || @last_error
          detail = @last_error.presence || err.presence || "unknown error"
          raise Error, "exit #{status.exitstatus}: #{detail}"
        end
      end
    end
  end
end
