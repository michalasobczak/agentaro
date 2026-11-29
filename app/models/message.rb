class Message < ApplicationRecord
  # queued - wiadomosc uzytkownika wyslana w trakcie odpowiedzi modelu; trafi do nastepnej tury.
  STATUSES = %w[pending queued ok error].freeze

  belongs_to :conversation, touch: true # updated_at rozmowy = ostatnia aktywnosc
  has_many :tool_calls, -> { order(:id) }, dependent: :destroy

  validates :role, inclusion: { in: %w[user assistant] }
  validates :status, inclusion: { in: STATUSES }

  scope :pending, -> { where(status: "pending") }

  def pending? = status == "pending"
  def queued? = status == "queued"
  def error? = status == "error"
end
