class ToolCall < ApplicationRecord
  STATUSES = %w[requested ok error denied].freeze

  belongs_to :message
  validates :name, presence: true
  validates :status, inclusion: { in: STATUSES }
end
