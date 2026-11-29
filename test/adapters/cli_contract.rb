# Wspolne testy kontraktowe dla kazdego adaptera CLI (SPEC 001 / 002, bramka Contract).
# Klasa testowa definiuje #build_adapter(command) oraz stale fixture:
#   tool_transcript   - tura z tekstem, narzedziem i wynikiem
#   denied_transcript - tura z narzedziem odrzuconym przez uprawnienia
# Komenda musi zachowywac sie jak test/fixtures/files/fake_claude.
module CliContract
  FAKE = Rails.root.join("test/fixtures/files/fake_claude").to_s

  # Klucze FAKE_* trafiaja do ENV fałszywego CLI, pozostale sa opcjami adapter.stream.
  def collect(adapter, **all)
    env, opts = all.partition { |k, _| k.to_s.start_with?("FAKE_") }.map(&:to_h)
    events = []
    env.each { |k, v| ENV[k.to_s] = v }
    adapter.stream(prompt: opts.delete(:prompt) || "x", cwd: Rails.root.to_s, **opts) { |e| events << e }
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

  def test_emits_text_deltas_full_text_and_done
    events = collect(build_adapter(FAKE), FAKE_TRANSCRIPT: tool_transcript)
    assert events.any? { |e| e.type == :text_delta && e.text.present? }, "brak :text_delta"
    assert events.any? { |e| e.type == :text && e.text.present? }, "brak :text"
    assert_equal :done, events.last.type
    assert_equal "ok", events.last.status
  end

  def test_tool_call_and_result_are_linked_by_call_id
    events = collect(build_adapter(FAKE), FAKE_TRANSCRIPT: tool_transcript)
    call = events.find { |e| e.type == :tool_call }
    result = events.find { |e| e.type == :tool_result }
    assert call.name.present?
    assert_kind_of Hash, call.arguments
    assert_equal call.call_id, result.call_id
    assert_equal "ok", result.status
  end

  def test_denied_tool_is_reported_with_call_id
    events = collect(build_adapter(FAKE), FAKE_TRANSCRIPT: denied_transcript)
    call = events.find { |e| e.type == :tool_call }
    denied = events.find { |e| e.type == :tool_denied }
    assert denied, "brak :tool_denied"
    assert_equal call.call_id, denied.call_id
  end

  def test_nonzero_exit_raises_cli_error_with_detail
    error = assert_raises(Cli::Base::Error) do
      collect(build_adapter(FAKE), FAKE_EXIT: "2", FAKE_STDERR: "boom")
    end
    assert_match(/exit 2: boom/, error.message)
  end

  def test_prompt_goes_through_stdin_not_argv
    rec = recorded_call(prompt: "--help to nie flaga")
    assert_equal "--help to nie flaga", rec["stdin"]
    refute_includes rec["argv"], "--help to nie flaga"
  end

  def test_new_session_uses_session_id_and_resume_uses_resume
    first = recorded_call(session_id: "abc-123", resume: false)
    assert_equal "abc-123", first["argv"][first["argv"].index("--session-id") + 1]
    refute_includes first["argv"], "--resume"

    second = recorded_call(session_id: "abc-123", resume: true)
    assert_equal "abc-123", second["argv"][second["argv"].index("--resume") + 1]
    refute_includes second["argv"], "--session-id"
  end

  def test_permission_mode_and_system_prompt_are_passed
    rec = recorded_call(permission_mode: "acceptEdits", system_prompt: "Pisz po polsku")
    assert_equal "acceptEdits", rec["argv"][rec["argv"].index("--permission-mode") + 1]
    assert_equal "Pisz po polsku", rec["argv"][rec["argv"].index("--append-system-prompt") + 1]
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
end
