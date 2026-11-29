class Conversation < ApplicationRecord
  belongs_to :project
  has_many :messages, -> { order(:id) }, dependent: :destroy
  validates :provider_key, presence: true
  validates :mode, inclusion: { in: %w[single] }

  def provider
    CliProvider.find_by!(key: provider_key)
  end
end
