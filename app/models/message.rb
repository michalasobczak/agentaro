class Message < ApplicationRecord
  # queued - a user message sent while the model was answering; delivered in the next turn.
  STATUSES = %w[pending queued ok error].freeze
  # system - a note in the thread (e.g. "Switched to OpenCode"); never sent to a CLI.
  ROLES = %w[user assistant system].freeze

  belongs_to :conversation, touch: true # conversation.updated_at = last activity
  has_many :tool_calls, -> { order(:id) }, dependent: :destroy

  validates :role, inclusion: { in: ROLES }
  validates :status, inclusion: { in: STATUSES }

  scope :pending, -> { where(status: "pending") }

  def pending? = status == "pending"
  def queued? = status == "queued"
  def error? = status == "error"
  def analysis? = kind == "analysis"

  # Who wrote it: "You" or the CLI (and model) that produced the answer (SPEC 006 G5).
  def author_label
    return "You" if role == "user"
    return "Analysis · #{CliProvider.label(provider, model)}" if analysis?
    CliProvider.label(provider.presence || conversation.provider_key, model)
  end
end
