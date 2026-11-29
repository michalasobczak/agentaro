require "test_helper"
require_relative "../cli_contract"

module Cli
  class CodexTest < ActiveSupport::TestCase
    include CliContract

    def build_adapter(command) = Cli::Codex.new(command: command, timeout: 10)
    def tool_transcript = file_fixture("codex_tool_turn.jsonl").to_s
    def denied_transcript = nil

    # Codex assigns thread ids itself: a new session passes none, resume uses `resume <id>`.
    def assert_new_session_argv(argv, sid)
      refute_includes argv, "resume"
      refute_includes argv, sid
    end

    def assert_resume_argv(argv, sid)
      assert_equal "resume", argv[3]
      assert_equal [sid, "-"], argv.last(2)
    end

    def assert_model_argv(argv, model) = assert_equal(model, argv_value(argv, "-m"))

    test "runs codex exec with JSON output outside git, prompt from stdin" do
      argv = recorded_call["argv"]
      assert_equal %w[exec --json --skip-git-repo-check], argv[0, 3]
      assert_equal "-", argv.last
    end

    test "permission modes map to the Codex sandbox" do
      assert_includes recorded_call(permission_mode: "bypassPermissions")["argv"],
                      "--dangerously-bypass-approvals-and-sandbox"
      assert_equal "workspace-write", argv_value(recorded_call(permission_mode: "acceptEdits")["argv"], "-s")
      assert_equal "workspace-write", argv_value(recorded_call(permission_mode: "default")["argv"], "-s")
      assert_equal "read-only", argv_value(recorded_call(permission_mode: "plan")["argv"], "-s")
      resumed = recorded_call(permission_mode: "plan", session_id: "t1", resume: true)["argv"]
      refute_includes resumed, "-s"
      assert_equal 'sandbox_mode="read-only"', argv_value(resumed, "-c")
      bypass_resumed = recorded_call(permission_mode: "bypassPermissions", session_id: "t1", resume: true)["argv"]
      assert_includes bypass_resumed, "--dangerously-bypass-approvals-and-sandbox"
    end

    test "project instructions open a new session, not a resumed one" do
      assert_equal "Project instructions:\nAnswer in English\n\nhi",
                   recorded_call(prompt: "hi", system_prompt: "Answer in English")["stdin"]
      assert_equal "hi", recorded_call(prompt: "hi", system_prompt: "Answer in English",
                                       session_id: "t1", resume: true)["stdin"]
    end

    test "shell command carries the command and its output, messages are separate blocks" do
      events = collect(build_adapter(FAKE), FAKE_TRANSCRIPT: tool_transcript)
      call = events.find { |e| e.type == :tool_call }
      assert_equal "shell", call.name
      assert_equal({ "command" => "/bin/zsh -lc date" }, call.arguments)
      assert_match(/CET 2026/, events.find { |e| e.type == :tool_result }.text)
      assert_equal 2, events.count { |e| e.type == :text }
      assert_equal "01a22812-b102-7cb0-8afc-237f4548b3c3", events.find { |e| e.type == :session }.text
    end

    test "file change is shown as an edit tool with paths" do
      events = collect(build_adapter(FAKE), FAKE_TRANSCRIPT: file_fixture("codex_file_change_turn.jsonl").to_s)
      call = events.find { |e| e.type == :tool_call }
      assert_equal "edit", call.name
      result = events.find { |e| e.type == :tool_result }
      assert_equal "ok", result.status
      assert_equal "add /work/project/x.txt", result.text
    end

    test "failed command is a tool error with exit code" do
      file = Tempfile.new(["codex", ".jsonl"])
      file.write(%({"type":"item.completed","item":{"id":"i1","type":"command_execution","command":"false","aggregated_output":"","exit_code":1,"status":"failed"}}\n))
      file.flush
      events = collect(build_adapter(FAKE), FAKE_TRANSCRIPT: file.path)
      assert_equal "shell", events.find { |e| e.type == :tool_call }.name
      result = events.find { |e| e.type == :tool_result }
      assert_equal "error", result.status
      assert_equal "(exit code 1)", result.text
    ensure
      file&.close!
    end

    test "turn failure is surfaced with Codex's message, warnings are not" do
      error = assert_raises(Cli::Base::Error) do
        collect(build_adapter(FAKE), FAKE_TRANSCRIPT: file_fixture("codex_error_turn.jsonl").to_s, FAKE_EXIT: "1")
      end
      assert_equal "exit 1: The 'no-such-model-xyz' model is not supported when using Codex with a ChatGPT account.",
                   error.message
    end

    test "models come from the Codex cache without hidden ones" do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, "models_cache.json"),
                   { models: [{ slug: "gpt-a", visibility: "list" }, { slug: "gpt-hidden", visibility: "hide" },
                              { slug: "gpt-b", visibility: "list" }] }.to_json)
        Cli::Codex.reset_models_cache!
        with_fake_env(CODEX_HOME: dir) { assert_equal %w[gpt-a gpt-b], Cli::Codex.models }
        Cli::Codex.reset_models_cache!
        with_fake_env(CODEX_HOME: File.join(dir, "missing")) { assert_equal [], Cli::Codex.models }
      end
    ensure
      Cli::Codex.reset_models_cache!
    end
  end
end
