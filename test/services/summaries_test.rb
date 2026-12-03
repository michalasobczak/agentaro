# encoding: utf-8
require "test_helper"

# SPEC 016: one-sentence summaries of a channel's messages.
class SummariesTest < ActiveSupport::TestCase
  class Recorder
    attr_reader :calls
    def initialize(answer = nil, &block) = (@calls = []; @answer = answer; @block = block)
    def call(batch)
      @calls << batch.map(&:id)
      @block ? @block.call(batch) : @answer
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
    @short = @channel.messages.create!(role: "user", content: "@all  Which one   for a Rails refactor?")
    @long = @channel.messages.create!(role: "assistant", provider: "claude_code", content: "Claude. " * 40)
    @codex = @channel.messages.create!(role: "assistant", provider: "codex", content: "Small steps with tests.")
    @channel.messages.create!(role: "system", content: "Codex joined")
    @channel.messages.create!(role: "user", kind: "command", content: "/vote")
    @channel.messages.create!(role: "assistant", provider: "codex", content: "", status: "pending")
    @b = Broadcasts.new
  end

  test "only finished owner and participant messages are summarized" do
    assert_equal [@short, @long, @codex].map(&:id), Summaries.unsummarized(@channel).pluck(:id)
  end

  test "a short owner message is its own summary; the rest go to the model in one call" do
    summarizer = Recorder.new { |batch| batch.to_h { |m| [m.id, "  Said   #{m.id}. "] } }
    updated_at = @channel.reload.updated_at
    Summaries::Runner.new(@channel, summarizer: summarizer, broadcaster: @b).call

    assert_equal "@all Which one for a Rails refactor?", @short.reload.summary
    assert_equal [[@long.id, @codex.id]], summarizer.calls
    assert_equal "Said #{@long.id}.", @long.reload.summary
    assert_equal "Said #{@codex.id}.", @codex.reload.summary
    assert_equal ["pins-panel", "pins-panel"], @b.replaced
    assert_equal updated_at, @channel.reload.updated_at, "a summary is not activity"
    assert_empty Summaries.unsummarized(@channel)
  end

  test "a failing call leaves messages unsummarized; the fallback is the first sentence" do
    summarizer = Recorder.new { raise Summaries::Summarizer::Error, "exit 1" }
    Summaries::Runner.new(@channel, summarizer: summarizer, broadcaster: @b).call
    assert_nil @codex.reload.summary
    assert_equal "Small steps with tests.", @codex.summary_line
    assert_equal "Claude.", @long.reload.summary_line
  end

  test "batches of at most BATCH messages" do
    (Summaries::BATCH + 2).times { |i| @channel.messages.create!(role: "assistant", provider: "codex", content: "Point #{i} " * 20) }
    summarizer = Recorder.new({})
    Summaries::Runner.new(@channel, summarizer: summarizer, broadcaster: @b).call
    assert_equal [Summaries::BATCH, 4], summarizer.calls.map(&:size)
  end

  test "plain text drops tables, code and Markdown marks" do
    m = Message.new(role: "assistant", content: "## Pick\n\n| a | b |\n|---|---|\n\n```ruby\nx\n```\n**Codex** for [diffs](http://x). Then more.")
    assert_equal "Pick Codex for diffs. Then more.", m.plain_text
    assert_equal "Pick Codex for diffs.", m.summary_line
  end

  test "the summarizer runs the CLI without tools in an empty directory and reads its JSON" do
    dir = Dir.mktmpdir
    script = File.join(dir, "fake")
    File.write(script, <<~RUBY)
      #!/usr/bin/env ruby
      require "json"
      input = $stdin.read
      File.write(#{File.join(dir, 'argv').inspect}, JSON.dump(argv: ARGV, cwd: Dir.pwd, prompt: input))
      ids = input.scan(/<message id="(\\d+)"/).flatten
      answer = "Here:\\n" + JSON.dump(ids.to_h { |id| [id, "summary of " + id] })
      puts JSON.dump(type: "result", is_error: false, result: answer)
    RUBY
    File.chmod(0o755, script)

    found = Summaries::Summarizer.new(command: script, model: "haiku").call([@long, @codex])
    assert_equal({ @long.id => "summary of #{@long.id}", @codex.id => "summary of #{@codex.id}" }, found)

    run = JSON.parse(File.read(File.join(dir, "argv")))
    assert_equal ["-p", "--model", "haiku", "--tools", "", "--no-session-persistence", "--output-format", "json"], run["argv"]
    assert_equal File.realpath(Summaries::Summarizer.workdir), File.realpath(run["cwd"])
    assert_includes run["prompt"], %(<message id="#{@codex.id}" author="Codex">)
  ensure
    FileUtils.rm_rf(dir)
  end

  test "an error answer from the CLI raises" do
    out = JSON.dump(type: "result", is_error: true, result: "rate limited")
    assert_raises(Summaries::Summarizer::Error) { Summaries::Summarizer.new.parse(out) }
    assert_raises(Summaries::Summarizer::Error) { Summaries::Summarizer.new.parse(JSON.dump(result: "no json")) }
  end

  test "request does nothing when disabled, for single conversations or when all is summarized" do
    assert_not Summaries.enabled?
    assert_nil Summaries.request(@channel)
    Rails.configuration.x.summaries_enabled = true
    single = Conversation.create!(project: @channel.project, mode: "single", provider_key: "claude_code")
    single.messages.create!(role: "user", content: "hi")
    assert_nil Summaries.request(single)
    Summaries.unsummarized(@channel).update_all(summary: "done")
    assert_nil Summaries.request(@channel)
  ensure
    Rails.configuration.x.summaries_enabled = false
  end
end
