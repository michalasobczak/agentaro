# SPEC 010: channel phases for /conclude and /vote.
class AddChannelPhases < ActiveRecord::Migration[8.1]
  def change
    add_column :conversations, :phase, :string, null: false, default: "discussing" # discussing concluding voting
    add_column :conversations, :phase_message_id, :integer # the command that started the phase
    add_column :conversations, :phase_arg, :string         # e.g. who writes the conclusion
  end
end
