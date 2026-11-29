class Message < ApplicationRecord
  belongs_to :conversation
  has_many :tool_calls, dependent: :destroy
  validates :role, inclusion: { in: %w[user assistant] }
  validates :status, inclusion: { in: %w[ok error] }
end
