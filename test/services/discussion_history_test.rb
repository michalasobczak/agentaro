# encoding: utf-8
require "test_helper"

# A long channel goes to Analyze / Conclusion as the Summary tree plus the latest statements.
class DiscussionHistoryTest < ActiveSupport::TestCase
  setup do
    fake_provider!
    project = Project.create!(group: Group.create!(name: "G"), name: "p", working_dir: Rails.root.to_s)
    @channel = Conversation.create!(project: project, mode: "channel", provider_key: "claude_code")
    @channel.participants.create!(provider_key: "claude_code", position: 0)
    @msgs = (1..10).map { |i| @channel.messages.create!(role: i.odd? ? "user" : "assistant", provider: "claude_code", content: "Statement #{i} " + "x" * 80) }
    @channel.messages.create!(role: "system", content: "note")
  end

  def para!(first, last, text, level: SummaryParagraph::PART, parent: nil)
    @channel.summary_paragraphs.create!(content: text, level: level, parent: parent, first_message_id: @msgs[first].id,
                                        last_message_id: @msgs[last].id, started_at: @msgs[first].created_at,
                                        ended_at: @msgs[last].created_at)
  end

  test "a short thread goes verbatim, as before" do
    text = Discussion::History.for_card(@channel)
    assert text.start_with?("Discussion:\n\n[##{@msgs.first.id} Owner]")
    assert_includes text, "Statement 10"
  end

  test "a long thread: whole summaries before the cut, a straddling one opened, the rest verbatim" do
    hour = para!(0, 5, "Hour story.", level: SummaryParagraph::HOUR)
    para!(0, 2, "Part A.", parent: hour)
    para!(3, 5, "Part B.", parent: hour)
    day = para!(6, 9, "Day story that runs past the cut.", level: SummaryParagraph::DAY)
    para!(6, 7, "Part C.", parent: day)
    para!(8, 9, "Part D.", parent: day)

    text = Discussion::History.for_card(@channel, full_limit: 300, tail_budget: 300)
    older = text[/Earlier discussion.*?Latest statements/m]
    latest = text[/Latest statements \(verbatim\):.*/m]

    assert_includes older, "[##{@msgs[0].id}–##{@msgs[5].id}"
    assert_includes older, "hour] Hour story."
    refute_includes older, "Part A.", "an entry ending before the cut is used whole"
    refute_includes older, "Day story", "an entry running past the cut is opened"
    assert_includes older, "part] Part C."
    assert_includes latest, "Statement 10"
    refute_includes latest, "Statement 6 "
    assert_includes text, "The discussion is long (10 statements"
  end

  test "older statements without a summary come as short excerpts, the oldest left out over the limit" do
    text = Discussion::History.for_card(@channel, full_limit: 300, tail_budget: 300)
    older = text[/Earlier discussion.*?Latest statements/m]
    assert_includes older, "[##{@msgs[0].id} Owner, excerpt] Statement 1"

    stub_gap = Discussion::History.gap_lines(@msgs.first(5)) # under the real limit: all kept
    assert_equal 5, stub_gap.size
  end
end
