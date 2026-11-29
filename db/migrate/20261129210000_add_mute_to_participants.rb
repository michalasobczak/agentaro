# SPEC 010 addendum (owner): a muted participant neither speaks nor reads. Messages written
# while it was muted stay hidden from it after unmuting.
class AddMuteToParticipants < ActiveRecord::Migration[8.1]
  def change
    add_column :participants, :muted, :boolean, null: false, default: false
    add_column :participants, :muted_since_id, :integer       # last message id when muting
    add_column :participants, :hidden_ranges, :text            # JSON [[from_id, to_id], ...] (exclusive from, inclusive to)
  end
end
