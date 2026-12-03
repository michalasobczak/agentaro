# SPEC 016: one paragraph of a channel's Summary tab, covering messages first..last.
class SummaryParagraph < ApplicationRecord
  belongs_to :conversation

  validates :content, presence: true
  validates :first_message_id, :last_message_id, presence: true

  scope :ordered, -> { order(:last_message_id, :id) }
end
