# Scripted fake CLIs and channel helpers for SPEC 009/010 tests.
module ChannelTestHelpers
  extend ActiveSupport::Concern

  included do
    setup do
      Discussion::Race.reset!
      @dir = Dir.mktmpdir("race")
      @project = Project.create!(group: Group.create!(name: "G"), name: "p", working_dir: Rails.root.to_s)
      @b = NullBroadcaster.new
    end

    teardown do
      Discussion::Race.reset!
      FileUtils.rm_rf(@dir)
    end
  end

  class NullBroadcaster
    def method_missing(name, *) = name.to_s.start_with?("broadcast") ? nil : super
    def respond_to_missing?(name, priv = false) = name.to_s.start_with?("broadcast") || super
  end

  # --- helpers: transcripts in each CLI's own format, providers backed by wrapper scripts ---

  def claude_lines(text)
    deltas = text.scan(/.{1,3}/m).map do |chunk|
      { type: "stream_event", event: { type: "content_block_delta", delta: { type: "text_delta", text: chunk } } }
    end
    [{ type: "system", subtype: "init", session_id: "claude-sess" }, *deltas,
     { type: "assistant", message: { content: [{ type: "text", text: text }] } },
     { type: "result", subtype: "success", is_error: false, result: text }]
  end

  def codex_lines(text)
    [{ type: "thread.started", thread_id: "codex-thread" }, { type: "turn.started" },
     { type: "item.completed", item: { id: "item_0", type: "agent_message", text: text } },
     { type: "turn.completed", usage: {} }]
  end

  def opencode_lines(text)
    [{ type: "text", sessionID: "ses_open", part: { text: text } }]
  end

  LINES = { "claude_code" => :claude_lines, "codex" => :codex_lines, "opencode" => :opencode_lines }.freeze
  NAMES = { "claude_code" => "Claude Code", "codex" => "Codex", "opencode" => "OpenCode" }.freeze

  # says: what the participant answers; delay: seconds before its first output.
  # wrapped: the fake CLI runs as a child of the script (like the Codex launcher), not via exec.
  def provider!(key, says:, delay: 0, tail: 0, wrapped: false)
    transcript = File.join(@dir, "#{key}.jsonl")
    File.write(transcript, send(LINES.fetch(key), says).map(&:to_json).join("\n") + "\n")
    script = File.join(@dir, key)
    File.write(script, <<~SH)
      #!/bin/sh
      export FAKE_TRANSCRIPT="#{transcript}" FAKE_FIRST_DELAY="#{delay}" FAKE_TAIL_DELAY="#{tail}" FAKE_RECORD="#{record(key)}"
      #{wrapped ? '' : 'exec '}"#{RbConfig.ruby}" "#{FakeCli::FAKE}" "$@"
    SH
    File.chmod(0o755, script)
    provider = CliProvider.find_or_initialize_by(key: key)
    provider.update!(name: NAMES.fetch(key), command: script, enabled: true)
  end

  def record(key) = File.join(@dir, "#{key}.rec")
  def calls(key) = File.exist?(record(key)) ? File.readlines(record(key)).map { |l| JSON.parse(l) } : []

  def channel!
    Discussion.create_channel!(@project)
  end

  def owner_says(channel, text)
    channel.messages.create!(role: "user", content: text)
  end

  def run_race(channel, forced: [])
    Discussion::Race.new(channel, forced: forced, broadcaster: @b).run
  end

  def statements(channel) = Discussion::Race.statements(channel).order(:id).to_a

end
