class Message < ApplicationRecord
  STATUSES = %w[pending ok error].freeze

  belongs_to :conversation
  has_many :tool_calls, -> { order(:id) }, dependent: :destroy

  validates :role, inclusion: { in: %w[user assistant] }
  validates :status, inclusion: { in: STATUSES }

  scope :pending, -> { where(status: "pending") }

  def pending? = status == "pending"
  def error? = status == "error"
end
