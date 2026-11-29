# Wspolne testy kontraktowe dla kazdego adaptera CLI (spec 001, bramka Contract).
# Adapter testowy musi byc zbudowany przez #build_adapter(command), a komenda
# musi zachowywac sie jak fake_claude (czyta ENV FAKE_TRANSCRIPT, FAKE_EXIT, FAKE_STDERR).
module CliContract
  FAKE = Rails.root.join("test/fixtures/files/fake_claude").to_s
  TRANSCRIPT = Rails.root.join("test/fixtures/files/claude_transcript.jsonl").to_s

  def collect(adapter, **env)
    events = []
    env.each { |k, v| ENV[k.to_s] = v }
    adapter.stream(prompt: "x", cwd: Rails.root.to_s) { |e| events << e }
    events
  ensure
    env.each_key { |k| ENV.delete(k.to_s) }
  end

  def test_emits_text_and_done
    events = collect(build_adapter(FAKE), FAKE_TRANSCRIPT: TRANSCRIPT)
    assert_includes events.select { |e| e.type == :text }.map(&:text), "Sprawdze plik."
    done = events.last
    assert_equal :done, done.type
    assert_equal "ok", done.status
  end

  def test_tool_call_and_result_are_linked_by_call_id
    events = collect(build_adapter(FAKE), FAKE_TRANSCRIPT: TRANSCRIPT)
    call = events.find { |e| e.type == :tool_call }
    result = events.find { |e| e.type == :tool_result }
    assert_equal "Read", call.name
    assert_equal({ "file_path" => "README.md" }, call.arguments)
    assert_equal call.call_id, result.call_id
    assert_equal "# Hello", result.text
    assert_equal "ok", result.status
  end

  def test_nonzero_exit_raises_cli_error
    error = assert_raises(Cli::Base::Error) do
      collect(build_adapter(FAKE), FAKE_TRANSCRIPT: TRANSCRIPT, FAKE_EXIT: "2", FAKE_STDERR: "boom")
    end
    assert_match(/exit 2: boom/, error.message)
  end

  def test_adapter_does_not_write_to_database
    before = [Message.count, ToolCall.count, Conversation.count]
    collect(build_adapter(FAKE), FAKE_TRANSCRIPT: TRANSCRIPT)
    assert_equal before, [Message.count, ToolCall.count, Conversation.count]
  end
end
