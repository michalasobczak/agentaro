class CliProvider < ApplicationRecord
  validates :key, presence: true, uniqueness: true
  validates :command, presence: true
  scope :enabled, -> { where(enabled: true) }
end
