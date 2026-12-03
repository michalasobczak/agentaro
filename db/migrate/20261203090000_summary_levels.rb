# SPEC 016 rev. 4: summaries form a tree - parts of a few minutes under hours, 4-hour blocks and days.
class SummaryLevels < ActiveRecord::Migration[8.1]
  def up
    add_column :summary_paragraphs, :level, :integer, default: 0, null: false
    add_reference :summary_paragraphs, :parent, foreign_key: false, index: true
    add_column :summary_paragraphs, :started_at, :datetime
    add_column :summary_paragraphs, :ended_at, :datetime
    execute <<~SQL
      UPDATE summary_paragraphs SET
        started_at = (SELECT created_at FROM messages WHERE messages.id = summary_paragraphs.first_message_id),
        ended_at = (SELECT created_at FROM messages WHERE messages.id = summary_paragraphs.last_message_id)
    SQL
  end

  def down
    remove_column :summary_paragraphs, :ended_at
    remove_column :summary_paragraphs, :started_at
    remove_reference :summary_paragraphs, :parent
    remove_column :summary_paragraphs, :level
  end
end
