class Group < ApplicationRecord
  include Archivable
  include Positioned

  has_many :projects, -> { order(:position, :id) }, dependent: :destroy
  has_many :conversations, through: :projects

  validates :name, presence: true

  scope :ordered, -> { order(:position, :id) }

  def busy? = conversations.joins(:messages).merge(Message.pending).exists?
end
