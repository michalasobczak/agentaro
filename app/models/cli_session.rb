# SPEC 006: one CLI session per (conversation, CLI). last_seen_message_id marks how far
# into the thread this CLI has read; newer messages are sent to it as catch-up.
class CliSession < ApplicationRecord
  belongs_to :conversation
  validates :provider_key, presence: true, uniqueness: { scope: :conversation_id }
end
