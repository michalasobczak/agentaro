# Shared contract tests for every CLI adapter (SPEC 001 / 002 / 006, Contract gate).
# The test class defines:
#   build_adapter(command)              - adapter instance running `command`
#   tool_transcript                     - recorded turn with text, a tool call and its result
#   denied_transcript                   - recorded turn with a denied tool (only if reports_denials?)
#   assert_new_session_argv(argv, sid)  - how a new session is started
#   assert_resume_argv(argv, sid)       - how a session is resumed
#   assert_model_argv(argv, model)      - how the model is passed
# Differences between CLIs are expressed only by the adapter's capability flags.
# The command must behave like test/fixtures/files/fake_claude.
module CliContract
  FAKE = Rails.root.join("test/fixtures/files/fake_claude").to_s

  def adapter_class = build_adapter(FAKE).class

  # FAKE_* keys go to the fake CLI's ENV, the rest are adapter.stream options.
  def collect(adapter, **all)
    env, opts = all.partition { |k, _| k.to_s.start_with?("FAKE_") }.map(&:to_h)
    events = []
    env.each { |k, v| ENV[k.to_s] = v }
    adapter.stream(prompt: opts.delete(:prompt) || "x", cwd: opts.delete(:cwd) || Rails.root.to_s, **opts) { |e| events << e }
    events
  ensure
    env&.each_key { |k| ENV.delete(k.to_s) }
  end

  def recorded_call(**opts)
    file = Tempfile.new("fake_record")
    collect(build_adapter(FAKE), FAKE_TRANSCRIPT: tool_transcript, FAKE_RECORD: file.path, **opts)
    JSON.parse(File.readlines(file.path).last)
  ensure
    file&.close!
  end

  def test_emits_full_text_and_done
    events = collect(build_adapter(FAKE), FAKE_TRANSCRIPT: tool_transcript)
    assert events.any? { |e| e.type == :text && e.text.present? }, "no :text"
    assert_equal :done, events.last.type
    assert_equal "ok", events.last.status
  end

  def test_emits_text_deltas_when_supported
    skip "#{adapter_class} does not stream deltas" unless adapter_class.streams_deltas?
    events = collect(build_adapter(FAKE), FAKE_TRANSCRIPT: tool_transcript)
    assert events.any? { |e| e.type == :text_delta && e.text.present? }, "no :text_delta"
  end

  def test_reports_the_session_id_used_by_the_cli
    events = collect(build_adapter(FAKE), FAKE_TRANSCRIPT: tool_transcript)
    sessions = events.select { |e| e.type == :session }
    assert_equal 1, sessions.size
    assert sessions.first.text.present?
  end

  def test_tool_call_and_result_are_linked_by_call_id
    events = collect(build_adapter(FAKE), FAKE_TRANSCRIPT: tool_transcript)
    call = events.find { |e| e.type == :tool_call }
    result = events.find { |e| e.type == :tool_result }
    assert call.name.present?
    assert_kind_of Hash, call.arguments
    assert_equal call.call_id, result.call_id
    assert_equal "ok", result.status
    assert result.text.present?
  end

  def test_denied_tool_is_reported_with_call_id
    skip "#{adapter_class} does not report denials" unless adapter_class.reports_denials?
    events = collect(build_adapter(FAKE), FAKE_TRANSCRIPT: denied_transcript)
    call = events.find { |e| e.type == :tool_call }
    denied = events.find { |e| e.type == :tool_denied }
    assert denied, "no :tool_denied"
    assert_equal call.call_id, denied.call_id
  end

  def test_nonzero_exit_raises_cli_error_with_detail
    error = assert_raises(Cli::Base::Error) do
      collect(build_adapter(FAKE), FAKE_EXIT: "2", FAKE_STDERR: "boom")
    end
    assert_match(/exit 2: boom/, error.message)
  end

  def test_prompt_goes_through_stdin_not_argv
    rec = recorded_call(prompt: "--help is not a flag")
    assert_equal "--help is not a flag", rec["stdin"]
    refute_includes rec["argv"], "--help is not a flag"
  end

  def test_new_session_and_resume_argv
    assert_new_session_argv(recorded_call(session_id: "abc-123", resume: false)["argv"], "abc-123")
    assert_resume_argv(recorded_call(session_id: "abc-123", resume: true)["argv"], "abc-123")
  end

  def test_model_is_passed
    assert_model_argv(recorded_call(model: "vendor/model-x")["argv"], "vendor/model-x")
    rec = recorded_call
    refute_includes rec["argv"], "vendor/model-x"
  end

  def test_on_spawn_receives_pid_of_running_process
    pids = []
    collect(build_adapter(FAKE), FAKE_TRANSCRIPT: tool_transcript, on_spawn: ->(pid) { pids << pid })
    assert_equal 1, pids.size
    assert_kind_of Integer, pids.first
  end

  def test_adapter_does_not_write_to_database
    before = [Message.count, ToolCall.count, Conversation.count]
    collect(build_adapter(FAKE), FAKE_TRANSCRIPT: tool_transcript)
    assert_equal before, [Message.count, ToolCall.count, Conversation.count]
  end

  # The CLI runs in the project directory, and PWD says so too (OpenCode reads PWD).
  def test_runs_in_the_project_directory_with_matching_pwd
    Dir.mktmpdir do |dir|
      rec = recorded_call(cwd: dir)
      assert_equal File.realpath(dir), File.realpath(rec["cwd"])
      assert_equal dir, rec["pwd"]
    end
  end

  def argv_value(argv, flag) = argv[argv.index(flag) + 1]
end
