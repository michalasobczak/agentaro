# encoding: utf-8
require "test_helper"

# SPEC 016: the Summary tab — paragraphs, each covering a few minutes of a channel.
class SummariesTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  class Recorder
    attr_reader :calls
    def initialize(&block) = (@calls = []; @block = block)
    def call(batch, previous: nil)
      @calls << { ids: batch.map(&:id), previous: previous }
      @block ? @block.call(batch) : "Paragraph #{@calls.size}."
    end
  end

  class Broadcasts
    attr_reader :replaced
    def initialize = @replaced = []
    def broadcast_replace_to(_stream, target:, **) = @replaced << target
  end

  setup do
    fake_provider!
    CliProvider.create!(key: "codex", name: "Codex", command: "codex", enabled: true)
    project = Project.create!(group: Group.create!(name: "G"), name: "p", working_dir: Rails.root.to_s)
    @channel = Conversation.create!(project: project, mode: "channel", provider_key: "claude_code")
    @channel.participants.create!(provider_key: "claude_code", position: 0)
    @channel.participants.create!(provider_key: "codex", position: 1)
    @ask = @channel.messages.create!(role: "user", content: "@all Which one for a Rails refactor?")
    @claude = @channel.messages.create!(role: "assistant", provider: "claude_code", content: "Claude, for long work.")
    @codex = @channel.messages.create!(role: "assistant", provider: "codex", content: "Small steps with tests.")
    @channel.messages.create!(role: "system", content: "Codex joined")
    @channel.messages.create!(role: "user", kind: "command", content: "/vote")
    @channel.messages.create!(role: "assistant", provider: "codex", content: "", status: "pending")
    @b = Broadcasts.new
    AgentaroRuntime::SUMMARIES.clear
  end

  teardown { AgentaroRuntime::SUMMARIES.clear }

  test "only finished owner and participant messages after the last paragraph are material" do
    assert_equal [@ask, @claude, @codex].map(&:id), Summaries.unsummarized(@channel).pluck(:id)
    @channel.summary_paragraphs.create!(content: "x", first_message_id: @ask.id, last_message_id: @claude.id)
    assert_equal [@codex.id], Summaries.unsummarized(@channel).pluck(:id)
  end

  test "one paragraph per part, with the previous paragraph as context" do
    summarizer = Recorder.new
    updated_at = @channel.reload.updated_at
    Summaries::Runner.new(@channel, summarizer: summarizer, broadcaster: @b).call

    para = @channel.summary_paragraphs.sole
    assert_equal ["Paragraph 1.", @ask.id, @codex.id], [para.content, para.first_message_id, para.last_message_id]
    assert_equal [{ ids: [@ask.id, @claude.id, @codex.id], previous: nil }], summarizer.calls
    assert_equal ["pins-panel"], @b.replaced
    assert_equal updated_at, @channel.reload.updated_at, "a summary is not activity"

    later = @channel.messages.create!(role: "assistant", provider: "claude_code", content: "Agreed.")
    Summaries::Runner.new(@channel, summarizer: summarizer, broadcaster: @b).call
    assert_equal({ ids: [later.id], previous: "Paragraph 1." }, summarizer.calls.last)
    assert_equal 2, @channel.summary_paragraphs.count
  end

  test "an older channel is caught up in parts of at most BATCH messages" do
    (Summaries::BATCH + 2).times { |i| @channel.messages.create!(role: "assistant", provider: "codex", content: "Point #{i}") }
    summarizer = Recorder.new
    Summaries::Runner.new(@channel, summarizer: summarizer, broadcaster: @b).call
    assert_equal [Summaries::BATCH, 5], summarizer.calls.map { |c| c[:ids].size }
    assert_equal 2, @channel.summary_paragraphs.count
  end

  test "a failing call writes nothing; the messages wait for the next try" do
    summarizer = Recorder.new { raise Summaries::Summarizer::Error, "exit 1" }
    Summaries::Runner.new(@channel, summarizer: summarizer, broadcaster: @b).call
    assert_empty @channel.summary_paragraphs
    assert_equal 3, Summaries.unsummarized(@channel).count
  end

  test "the next paragraph is due a few minutes after its oldest message, scheduled once" do
    Rails.configuration.x.summaries_enabled = true
    @ask.update_columns(created_at: 1.minute.ago)
    freeze_time do
      assert_in_delta (1.minute.ago + Summaries.delay).to_f, Summaries.due_at(@channel).to_f, 1
      assert_enqueued_with(job: SummaryJob, args: [@channel.id], at: Summaries.due_at(@channel)) { Summaries.request(@channel) }
      assert_no_enqueued_jobs { Summaries.request(@channel) }
    end
  ensure
    Rails.configuration.x.summaries_enabled = false
  end

  test "request does nothing when disabled, for single conversations or without new material" do
    assert_no_enqueued_jobs { Summaries.request(@channel) }
    Rails.configuration.x.summaries_enabled = true
    single = Conversation.create!(project: @channel.project, mode: "single", provider_key: "claude_code")
    single.messages.create!(role: "user", content: "hi")
    @channel.summary_paragraphs.create!(content: "x", first_message_id: @ask.id, last_message_id: @codex.id)
    assert_no_enqueued_jobs do
      Summaries.request(single)
      Summaries.request(@channel)
    end
  ensure
    Rails.configuration.x.summaries_enabled = false
  end

  test "after a failed call the next try waits the usual delay" do
    Rails.configuration.x.summaries_enabled = true
    AgentaroRuntime::SUMMARIES[@channel.id] = :scheduled
    failing = Recorder.new { raise Summaries::Summarizer::Error, "busy" }
    freeze_time do
      assert_enqueued_with(job: SummaryJob, at: Time.current + Summaries.delay) do
        Summaries.run(@channel.id, summarizer: failing, broadcaster: @b)
      end
    end
    assert_equal :scheduled, AgentaroRuntime::SUMMARIES[@channel.id]
  ensure
    Rails.configuration.x.summaries_enabled = false
  end

  test "the summarizer runs the CLI without tools in an empty directory and returns the paragraph" do
    dir = Dir.mktmpdir
    script = File.join(dir, "fake")
    File.write(script, <<~RUBY)
      #!/usr/bin/env ruby
      require "json"
      input = $stdin.read
      File.write(#{File.join(dir, 'argv').inspect}, JSON.dump(argv: ARGV, cwd: Dir.pwd, prompt: input))
      puts JSON.dump(type: "result", is_error: false, result: "```\\n**Codex** wants small steps.\\n```")
    RUBY
    File.chmod(0o755, script)

    text = Summaries::Summarizer.new(command: script, model: "haiku").call([@ask, @codex], previous: "Earlier part.")
    assert_equal "**Codex** wants small steps.", text

    run = JSON.parse(File.read(File.join(dir, "argv")))
    assert_equal ["-p", "--model", "haiku", "--tools", "", "--no-session-persistence", "--output-format", "json"], run["argv"]
    assert_equal File.realpath(Summaries::Summarizer.workdir), File.realpath(run["cwd"])
    assert_includes run["prompt"], %(<message id="#{@codex.id}" author="Codex">)
    assert_includes run["prompt"], %(<message id="#{@ask.id}" author="You">)
    assert_includes run["prompt"], "context only, do not repeat it):\nEarlier part."
    assert_includes run["prompt"], "1 to 3 sentences"
  ensure
    FileUtils.rm_rf(dir)
  end

  test "an error or empty answer from the CLI raises" do
    assert_raises(Summaries::Summarizer::Error) { Summaries::Summarizer.new.parse(JSON.dump(is_error: true, result: "limit")) }
    assert_raises(Summaries::Summarizer::Error) { Summaries::Summarizer.new.parse(JSON.dump(result: "  ")) }
    assert_raises(Summaries::Summarizer::Error) { Summaries::Summarizer.new.parse("not json") }
  end
end
