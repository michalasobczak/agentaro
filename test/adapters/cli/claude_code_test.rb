require "test_helper"
require_relative "../cli_contract"

module Cli
  class ClaudeCodeTest < ActiveSupport::TestCase
    include CliContract

    def build_adapter(command) = Cli::ClaudeCode.new(command: command, timeout: 10)
    def tool_transcript = file_fixture("claude_tool_turn.jsonl").to_s
    def denied_transcript = file_fixture("claude_denied_turn.jsonl").to_s

    def assert_new_session_argv(argv, sid)
      assert_equal sid, argv_value(argv, "--session-id")
      refute_includes argv, "--resume"
    end

    def assert_resume_argv(argv, sid)
      assert_equal sid, argv_value(argv, "--resume")
      refute_includes argv, "--session-id"
    end

    def assert_model_argv(argv, model) = assert_equal(model, argv_value(argv, "--model"))

    test "permission mode and system prompt are passed as flags" do
      argv = recorded_call(permission_mode: "acceptEdits", system_prompt: "Answer in English")["argv"]
      assert_equal "acceptEdits", argv_value(argv, "--permission-mode")
      assert_equal "Answer in English", argv_value(argv, "--append-system-prompt")
    end

    test "error result from CLI is surfaced even with exit 0" do
      file = Tempfile.new(["err", ".jsonl"])
      file.write(%({"type":"result","subtype":"success","is_error":true,"result":"Failed to authenticate"}\n))
      file.flush
      error = assert_raises(Cli::Base::Error) { collect(build_adapter(FAKE), FAKE_TRANSCRIPT: file.path) }
      assert_match(/Failed to authenticate/, error.message)
    ensure
      file&.close!
    end
  end
end
