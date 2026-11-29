require "test_helper"
require_relative "../cli_contract"

module Cli
  class OpenCodeTest < ActiveSupport::TestCase
    include CliContract

    def build_adapter(command) = Cli::OpenCode.new(command: command, timeout: 10)
    def tool_transcript = file_fixture("opencode_tool_turn.jsonl").to_s
    def denied_transcript = nil

    # OpenCode assigns session ids itself: a new session passes none, resume uses -s.
    def assert_new_session_argv(argv, sid)
      refute_includes argv, "-s"
      refute_includes argv, sid
    end

    def assert_resume_argv(argv, sid) = assert_equal(sid, argv_value(argv, "-s"))
    def assert_model_argv(argv, model) = assert_equal(model, argv_value(argv, "-m"))

    test "runs opencode run with JSON output" do
      argv = recorded_call["argv"]
      assert_equal %w[run --format json], argv[0, 3]
    end

    test "bypassPermissions adds --auto, other modes do not" do
      assert_includes recorded_call(permission_mode: "bypassPermissions")["argv"], "--auto"
      refute_includes recorded_call(permission_mode: "acceptEdits")["argv"], "--auto"
    end

    test "project instructions open a new session, not a resumed one" do
      assert_equal "Project instructions:\nAnswer in English\n\nhi",
                   recorded_call(prompt: "hi", system_prompt: "Answer in English")["stdin"]
      assert_equal "hi", recorded_call(prompt: "hi", system_prompt: "Answer in English",
                                       session_id: "ses_1", resume: true)["stdin"]
    end

    test "provider error event is surfaced with its message only" do
      error = assert_raises(Cli::Base::Error) do
        collect(build_adapter(FAKE), FAKE_TRANSCRIPT: file_fixture("opencode_error_turn.jsonl").to_s, FAKE_EXIT: "1")
      end
      assert_equal "exit 1: User not found.", error.message
    end

    LIMIT_LOG = 'timestamp=2026-11-29T21:43:49.080Z level=ERROR run=227accdc message="stream error" ' \
                "providerID=opencode-go modelID=deepseek-v4.1-flash session.id=ses_1 small=false agent=build " \
                'mode=primary error.error="AI_APICallError: OpenCode Go usage limit reached (weekly, resets in 2h 17m). ' \
                'To keep going now, turn on Extra Usage or upgrade to Go Plus at https://opencode.ai/console/org_x'

    test "error logs are requested on stderr" do
      assert_equal %w[--print-logs --log-level ERROR], recorded_call["argv"][3, 3]
    end

    # OpenCode logs a provider error (usage limit) and then hangs with no output.
    test "a failed model call in the log ends the turn at once with its message" do
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      error = assert_raises(Cli::Base::Error) do
        collect(build_adapter(FAKE), FAKE_STDERR_FIRST: LIMIT_LOG, FAKE_HANG: "30")
      end
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 5
      assert_equal "OpenCode Go usage limit reached (weekly, resets in 2h 17m). To keep going now, " \
                   "turn on Extra Usage or upgrade to Go Plus", error.message
    end

    test "a failed title call does not end the turn" do
      title = LIMIT_LOG.sub("small=false agent=build", "small=true agent=title")
      events = collect(build_adapter(FAKE), FAKE_TRANSCRIPT: tool_transcript, FAKE_STDERR_FIRST: title)
      assert_equal "ok", events.last.status
    end

    test "tool call carries the bash command and its output" do
      events = collect(build_adapter(FAKE), FAKE_TRANSCRIPT: tool_transcript)
      call = events.find { |e| e.type == :tool_call }
      assert_equal "bash", call.name
      assert_equal({ "command" => "date" }, call.arguments)
      assert_match(/CET 2026/, events.find { |e| e.type == :tool_result }.text)
    end
  end
end
