class ToolCall < ApplicationRecord
  belongs_to :message
  validates :name, presence: true
end
