# SPEC 016: entries written by a server still running on the schema before 20261203090000 were
# saved without started_at/ended_at and broke the channel page. Fill them from their messages
# (or the entry's own creation time when a message is gone).
class BackfillSummaryTimes < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      UPDATE summary_paragraphs SET started_at = COALESCE(
        (SELECT created_at FROM messages WHERE messages.id = summary_paragraphs.first_message_id), created_at)
      WHERE started_at IS NULL
    SQL
    execute <<~SQL
      UPDATE summary_paragraphs SET ended_at = COALESCE(
        (SELECT created_at FROM messages WHERE messages.id = summary_paragraphs.last_message_id), started_at)
      WHERE ended_at IS NULL
    SQL
  end

  def down; end
end
