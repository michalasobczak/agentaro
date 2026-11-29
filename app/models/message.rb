class Message < ApplicationRecord
  # queued - a user message sent while the model was answering; delivered in the next turn.
  STATUSES = %w[pending queued ok error].freeze

  belongs_to :conversation, touch: true # conversation.updated_at = last activity
  has_many :tool_calls, -> { order(:id) }, dependent: :destroy

  validates :role, inclusion: { in: %w[user assistant] }
  validates :status, inclusion: { in: STATUSES }

  scope :pending, -> { where(status: "pending") }

  def pending? = status == "pending"
  def queued? = status == "queued"
  def error? = status == "error"
end
