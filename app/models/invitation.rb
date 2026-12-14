class Invitation < ApplicationRecord
  belongs_to :organization
  belongs_to :invited_by, class_name: "User"

  validates :email, presence: true
  validates :token, presence: true, uniqueness: true
  validates :expires_at, presence: true
  validate :expires_in_future, on: :create

  before_validation :generate_token

  scope :pending, -> { where(accepted_at: nil).where("expires_at > ?", Time.current) }
  scope :accepted, -> { where.not(accepted_at: nil) }
  scope :expired, -> { where("expires_at <= ?", Time.current) }

  def accepted?
    accepted_at.present?
  end

  def expired?
    expires_at <= Time.current
  end

  private

  def generate_token
    self.token ||= SecureRandom.urlsafe_base64(32)
  end

  def expires_in_future
    return if expires_at.blank? || expires_at > Time.current
    errors.add(:expires_at, "debe ser una fecha futura")
  end
end
