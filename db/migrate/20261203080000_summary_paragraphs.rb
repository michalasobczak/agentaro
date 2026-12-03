# SPEC 016 rev. 2: the Summary tab is paragraphs, each covering a few minutes of a channel,
# instead of one sentence per message.
class SummaryParagraphs < ActiveRecord::Migration[8.1]
  def change
    create_table :summary_paragraphs do |t|
      t.references :conversation, null: false, foreign_key: true
      t.text :content, null: false
      t.integer :first_message_id, null: false
      t.integer :last_message_id, null: false
      t.timestamps
    end
    remove_column :messages, :summary, :text
  end
end
