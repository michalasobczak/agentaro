# SPEC 009: discussion channels.
class AddDiscussionChannels < ActiveRecord::Migration[8.1]
  def change
    create_table :participants do |t|
      t.references :conversation, null: false, foreign_key: true
      t.string :provider_key, null: false
      t.string :model
      t.integer :position, null: false, default: 0
      t.string :state, null: false, default: "idle" # idle thinking speaking passed error
      t.timestamps
    end
    add_index :participants, %i[conversation_id provider_key], unique: true

    # "analysis" = cross-analysis result; nil = normal message.
    add_column :messages, :kind, :string
    # The CLI started a draft that was not posted (it lost the race for the floor).
    add_column :cli_sessions, :draft_discarded, :boolean, null: false, default: false
  end
end
