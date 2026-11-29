require "test_helper"
require_relative "../support/channel_test_helpers"

# SPEC 010: commands, /conclude and /vote with scripted fake CLIs.
class ChannelCommandsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include ChannelTestHelpers

  def parse(text, channel = @channel) = Discussion::Commands.parse(text, channel)

  test "parser: commands, aliases, arguments, @all, unknown commands, ordinary text" do
    provider!("claude_code", says: "x")
    provider!("codex", says: "x")
    @channel = channel!
    assert_equal "stop", parse("/stop").name
    assert_equal "conclude", parse("/decide").name
    assert_equal "conclude", parse("/FINAL focus on cost").name
    assert_equal "focus on cost", parse("/final focus on cost").args
    cmd = parse("/conclude @codex keep it short")
    assert_equal ["codex", "keep it short"], [cmd.target, cmd.args]
    assert_equal "Postgres or SQLite?", parse("/vote Postgres or SQLite?").args
    assert_equal "stop", parse("@all stop!").name
    assert_equal ["all", "what do you think?"], [parse("@all what do you think?").name, parse("@all what do you think?").args]
    assert_nil parse("Please check /etc/hosts")
    assert_nil parse("/etc/hosts is broken")
    assert_nil parse("hello @all")
    error = assert_raises(ConversationTurn::Invalid) { parse("/foo") }
    assert_match "/stop, /conclude, /vote", error.message
  end

  test "ballot parsing: valid, lowercase, own proposal, unknown letter, no ballot" do
    provider!("claude_code", says: "x")
    @channel = channel!
    vote = Discussion::Vote.new(@channel, question: nil, broadcaster: @b)
    a = @channel.messages.create!(role: "assistant", kind: "proposal", author: "A", provider: "claude_code", content: "a")
    b = @channel.messages.create!(role: "assistant", kind: "proposal", author: "B", provider: "codex", content: "b")
    ask = Struct.new(:text, :error) { def ok? = error.nil? && text.present? }
    parse = ->(text, own) { vote.send(:parse_ballot, ask.new(text, nil), [a, b], own) }
    assert_equal ["B", "simpler"], parse.("VOTE: B — simpler", "A")
    assert_equal ["B", "ok"], parse.("Thinking...\nvote: b - ok", "A")
    assert_nil parse.("VOTE: A — mine is best", "A").first
    assert_nil parse.("VOTE: C — nope", "A").first
    assert_nil parse.("I like both", "A").first
  end

  test "/stop stores a command note, stops and does not schedule anything" do
    provider!("codex", says: "x")
    @channel = channel!
    assert_no_enqueued_jobs(only: DiscussionRaceJob) { Discussion.post!(@channel, "/stop", broadcaster: @b) }
    assert @channel.messages.find_by(content: "/stop").command?
    assert_equal "Discussion stopped by the owner.", @channel.messages.last.content
    refute_includes Discussion::Prompt.readable(@channel).pluck(:content), "/stop"
  end

  test "@all question: everyone answers once, in order, without a race" do
    provider!("claude_code", says: "x")
    provider!("codex", says: "x")
    provider!("opencode", says: "x")
    @channel = channel!
    assert_enqueued_with(job: DiscussionRaceJob, args: ->(a) { a[2] == %w[claude_code codex opencode] }) do
      Discussion.post!(@channel, "@all opinions?", broadcaster: @b)
    end
    assert_nil @channel.messages.last(1).first.kind, "@all question is a normal message participants read"
  end

  test "/conclude: one closing statement each, then exactly one Conclusion" do
    provider!("claude_code", says: "**Decision**: SQLite (#1).") # also writes the conclusion
    provider!("codex", says: "Final: SQLite, with backups.")
    provider!("opencode", says: "PASS")
    @channel = channel!
    owner_says(@channel, "SQLite or Postgres?")
    command = @channel.messages.create!(role: "user", kind: "command", content: "/conclude backups")
    @channel.update!(phase: "concluding", phase_message_id: command.id, phase_arg: "claude_code")

    run_race(@channel) # first closing statement wins
    first = statements(@channel).last
    assert_includes calls(first.provider).last["stdin"], "wrap up"
    assert_includes calls(first.provider).last["stdin"], "backups"

    5.times do
      break if @channel.reload.phase == "discussing"
      run_race(@channel)
    end
    closing = statements(@channel).select { |m| m.id > command.id }
    assert_equal closing.map(&:provider).uniq.size, closing.size, "someone spoke twice while concluding"
    conclusions = @channel.messages.where(kind: "conclusion")
    assert_equal 1, conclusions.count
    assert_equal "claude_code", conclusions.first.provider
    assert_equal "discussing", @channel.reload.phase
  end

  test "/vote: proposals A-C, ballots, tally and winner" do
    provider!("claude_code", says: "Use SQLite.\n\nVOTE: B — Codex is right")
    provider!("codex", says: "Use Postgres.\nVOTE: A — fine")
    provider!("opencode", says: "Use SQLite with Litestream.\nVOTE: B — agreed")
    @channel = channel!
    command = @channel.messages.create!(role: "user", kind: "command", content: "/vote Which database?")
    @channel.update!(phase: "voting", phase_message_id: command.id)
    Discussion::Vote.new(@channel, question: "Which database?", broadcaster: @b, timeout: 20).run

    proposals = @channel.messages.where(kind: "proposal").order(:id)
    assert_equal %w[A B C], proposals.map(&:author)
    result = @channel.messages.find_by(kind: "vote_result")
    assert result, "no result card"
    letter_of = proposals.to_h { |p| [p.provider, p.author] }
    # Letters depend on finishing order: recompute the expected tally from each scripted ballot.
    voted = { "claude_code" => "B", "codex" => "A", "opencode" => "B" }
    expected = Hash.new(0)
    voted.each { |voter, letter| expected[letter] += 1 unless letter_of[voter] == letter }
    proposals.each do |p|
      assert_includes result.content, "| #{p.author} | #{CliProvider.label(p.provider, p.model)} | #{expected[p.author]} |"
    end
    assert_includes result.content, "**Question:** Which database?"
    assert_includes result.content, "Ballots"
    assert_match(/Winner|Tie|No valid votes/, result.content)
    assert_equal "discussing", @channel.reload.phase
    assert_includes calls("codex").last["stdin"], "VOTE: <letter>"
    assert letter_of.key?("codex")
  end

  test "an owner message cancels a running vote" do
    provider!("claude_code", says: "Slow proposal", delay: 30)
    provider!("codex", says: "Slow proposal", delay: 30)
    @channel = channel!
    @channel.participants.find_by(provider_key: "opencode")&.destroy
    command = @channel.messages.create!(role: "user", kind: "command", content: "/vote")
    @channel.update!(phase: "voting", phase_message_id: command.id)
    worker = Thread.new { Discussion::Vote.new(@channel, question: nil, broadcaster: @b, timeout: 60).run }
    50.times { break if Discussion::Race.running?(@channel.id); sleep 0.1 }

    Discussion.post!(@channel, "Never mind", broadcaster: @b)
    assert worker.join(15), "the vote did not stop"
    assert @channel.messages.exists?(role: "system", content: Discussion::Vote::CANCELLED_NOTE)
    assert_equal 0, @channel.messages.where(kind: "vote_result").count
    assert_equal "discussing", @channel.reload.phase
  end

  # SPEC 010 addendum (owner): mute = neither speaks nor reads.
  test "a muted participant is not asked and never reads what was written while muted" do
    provider!("claude_code", says: "PASS")
    provider!("codex", says: "PASS")
    @channel = channel!
    @channel.participants.find_by(provider_key: "opencode")&.destroy
    claude = @channel.participants.find_by(provider_key: "claude_code")
    owner_says(@channel, "Before mute")
    claude.mute!
    secret = owner_says(@channel, "Sensitive security detail")

    run_race(@channel)
    assert_empty calls("claude_code"), "a muted participant must not be asked"
    assert_includes calls("codex").last["stdin"], "Sensitive security detail"
    assert_empty Discussion.mentions(@channel, "@claude hi")

    claude.reload.unmute!
    owner_says(@channel, "After unmute")
    run_race(@channel)
    stdin = calls("claude_code").last["stdin"]
    assert_includes stdin, "Before mute"
    assert_includes stdin, "After unmute"
    refute_includes stdin, "Sensitive security detail"
    assert_includes stdin, Discussion::Prompt::HIDDEN_NOTE
    refute_includes Discussion::Prompt.analysis(@channel, provider_key: "claude_code"), "Sensitive security detail"
    assert_includes Discussion::Prompt.analysis(@channel, provider_key: "codex"), "Sensitive security detail"
    assert claude.hidden?(secret.id)
  end
end
