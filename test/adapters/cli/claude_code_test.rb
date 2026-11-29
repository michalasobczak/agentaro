require "test_helper"
require_relative "../cli_contract"

module Cli
  class ClaudeCodeTest < ActiveSupport::TestCase
    include CliContract

    def build_adapter(command) = Cli::ClaudeCode.new(command: command, timeout: 10)
    def tool_transcript = file_fixture("claude_tool_turn.jsonl").to_s
    def denied_transcript = file_fixture("claude_denied_turn.jsonl").to_s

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
