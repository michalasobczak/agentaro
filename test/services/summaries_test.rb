# encoding: utf-8
require "test_helper"

# SPEC 016: the Summary tab — paragraphs, each covering a few minutes of a channel.
class SummariesTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  class Recorder
    attr_reader :calls
    def initialize(&block) = (@calls = []; @block = block)
    attr_reader :folds
    def call(batch, previous: nil)
      @calls << { ids: batch.map(&:id), previous: previous }
      @block ? @block.call(batch) : "Paragraph #{@calls.size}."
    end

    def fold(texts, label:)
      (@folds ||= []) << { texts: texts, label: label }
      "Fold of #{label}."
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

  test "an entry saved without its time span takes it from its messages, so folding works" do
    @ask.update_columns(created_at: 3.hours.ago)
    entry = @channel.summary_paragraphs.create!(content: "Part.", first_message_id: @ask.id, last_message_id: @codex.id)
    assert_equal @ask.reload.created_at, entry.started_at
    assert_equal @codex.reload.created_at, entry.ended_at
    assert_nothing_raised { Summaries.fold_due_at(@channel) }
  end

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
      due = Summaries.due_at(@channel)
      assert_enqueued_with(job: SummaryJob, args: [@channel.id, due.to_f], at: due) { Summaries.request(@channel) }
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

  # --- folding into hours, 4-hour blocks and days ---

  def part!(at, text)
    msg = @channel.messages.create!(role: "assistant", provider: "codex", content: text, created_at: at)
    @channel.summary_paragraphs.create!(content: text, first_message_id: msg.id, last_message_id: msg.id,
                                        started_at: at, ended_at: at)
  end

  test "parts of a closed hour fold under an hour summary once the channel spans more than an hour" do
    @channel.messages.update_all(created_at: Time.utc(2026, 12, 1, 9, 0))
    @channel.summary_paragraphs.create!(content: "Start.", first_message_id: @ask.id, last_message_id: @codex.id,
                                        started_at: Time.utc(2026, 12, 1, 9, 0), ended_at: Time.utc(2026, 12, 1, 9, 2))
    part!(Time.utc(2026, 12, 1, 9, 40), "Later in nine.")
    lone = part!(Time.utc(2026, 12, 1, 10, 30), "Alone in ten.")
    summarizer = Recorder.new
    travel_to Time.utc(2026, 12, 1, 11, 5) do
      Summaries::Runner.new(@channel, summarizer: summarizer, broadcaster: @b).call
    end

    hour = @channel.summary_paragraphs.find_by!(level: SummaryParagraph::HOUR)
    assert_equal [{ texts: ["Start.", "Later in nine."], label: "Tue 1 Dec, 09:00–10:00" }], summarizer.folds
    assert_equal "Fold of Tue 1 Dec, 09:00–10:00.", hour.content
    assert_equal [@ask.id, Time.utc(2026, 12, 1, 9, 0)], [hour.first_message_id, hour.started_at]
    assert_equal 2, hour.children.count
    assert_nil lone.reload.parent_id, "a window with one entry is not folded"
    assert_equal 0, @channel.summary_paragraphs.where(level: [SummaryParagraph::FOUR_HOURS, SummaryParagraph::DAY]).count
  end

  test "an open window is not folded yet; its end is when the next pass is due" do
    @channel.messages.update_all(created_at: Time.utc(2026, 12, 1, 8, 0))
    part!(Time.utc(2026, 12, 1, 9, 10), "A.")
    part!(Time.utc(2026, 12, 1, 9, 20), "B.")
    travel_to Time.utc(2026, 12, 1, 9, 30) do
      assert_empty Summaries.foldable(@channel, closed_by: Time.current)
      assert_equal Time.utc(2026, 12, 1, 10, 0), Summaries.fold_due_at(@channel)
    end
  end

  test "a long channel folds hours into 4-hour blocks and blocks into days" do
    @channel.messages.update_all(created_at: Time.utc(2026, 11, 30, 9, 0))
    [[9, 5], [9, 30], [10, 5], [10, 40], [13, 10]].each { |h, m| part!(Time.utc(2026, 11, 30, h, m), "P#{h}:#{m}") }
    part!(Time.utc(2026, 12, 1, 9, 0), "Next day.")
    part!(Time.utc(2026, 12, 1, 9, 30), "Next day again.")
    summarizer = Recorder.new
    travel_to Time.utc(2026, 12, 2, 8, 0) do
      Summaries::Runner.new(@channel, summarizer: summarizer, broadcaster: @b).call
    end

    labels = summarizer.folds.map { |f| f[:label] }
    assert_equal ["Mon 30 Nov, 09:00–10:00", "Mon 30 Nov, 10:00–11:00", "Tue 1 Dec, 09:00–10:00",
                  "Mon 30 Nov, 08:00–12:00", "Mon 30 Nov"], labels
    day = @channel.summary_paragraphs.find_by!(level: SummaryParagraph::DAY, content: "Fold of Mon 30 Nov.")
    assert_equal [SummaryParagraph::FOUR_HOURS, SummaryParagraph::PART], day.children.order(:started_at).map(&:level)
    tops = @channel.summary_paragraphs.where(parent_id: nil).order(:started_at).map(&:level)
    assert_equal [SummaryParagraph::DAY, SummaryParagraph::HOUR], tops, "Tuesday has one entry (its hour), so no day summary"
  end

  test "a job replaced by an earlier one does nothing" do
    AgentaroRuntime::SUMMARIES[@channel.id] = { at: Time.current, running: false }
    summarizer = Recorder.new
    Summaries.run(@channel.id, at: 1.hour.from_now.to_f, summarizer: summarizer, broadcaster: @b)
    assert_empty summarizer.calls
  end

  test "after a failed call the next try waits the usual delay" do
    Rails.configuration.x.summaries_enabled = true
    failing = Recorder.new { raise Summaries::Summarizer::Error, "busy" }
    freeze_time do
      assert_enqueued_with(job: SummaryJob, at: Time.current + Summaries.delay) do
        Summaries.run(@channel.id, summarizer: failing, broadcaster: @b)
      end
    end
    assert_equal false, AgentaroRuntime::SUMMARIES[@channel.id][:running]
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

  class ScriptedSummarizer < Summaries::Summarizer
    attr_reader :prompts
    def initialize(answers) = (super(); @answers = answers; @prompts = [])
    private def run(prompt) = (@prompts << prompt; JSON.dump(result: @answers.shift))
  end

  test "the language is decided from the material and asked for last" do
    assert_equal "Polish", Summaries::Summarizer.language(["Rozwiązał 7 z 15 zadań, `sdd` działa lepiej niż `star`."])
    assert_equal "English", Summaries::Summarizer.language(["Two spaces for Ruby, as RuboCop does by default."])
    assert_nil Summaries::Summarizer.language(["ok"])
    polish = @channel.messages.create!(role: "user", content: "Zrób przegląd zmian i powiedz, czy są gotowe do scalenia.")
    s = ScriptedSummarizer.new(["Właściciel poprosił o przegląd zmian przed scaleniem."])
    s.call([polish])
    assert s.prompts.sole.end_with?("Write the story in Polish, whatever other instructions say about language. Reply with the story only.\n")
  end

  test "an answer in the wrong language is asked for once more, then the pass fails" do
    polish = @channel.messages.create!(role: "user", content: "Zrób przegląd zmian i powiedz, czy są gotowe do scalenia.")
    english = "The owner asked for a review of the changes before merging them into main."
    s = ScriptedSummarizer.new([english, "Właściciel poprosił o przegląd zmian przed scaleniem."])
    assert_equal "Właściciel poprosił o przegląd zmian przed scaleniem.", s.call([polish])
    assert_includes s.prompts.last, "Your previous answer was not in Polish."
    assert_raises(Summaries::Summarizer::Error) { ScriptedSummarizer.new([english, english]).call([polish]) }
  end

  test "an error or empty answer from the CLI raises" do
    assert_raises(Summaries::Summarizer::Error) { Summaries::Summarizer.new.parse(JSON.dump(is_error: true, result: "limit")) }
    assert_raises(Summaries::Summarizer::Error) { Summaries::Summarizer.new.parse(JSON.dump(result: "  ")) }
    assert_raises(Summaries::Summarizer::Error) { Summaries::Summarizer.new.parse("not json") }
  end
end
