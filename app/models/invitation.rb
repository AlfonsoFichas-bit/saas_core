# frozen_string_literal: true

require "digest"

class Invitation < ApplicationRecord
  belongs_to :organization
  belongs_to :invited_by, class_name: "User"

  attr_reader :raw_token

  validates :email, presence: true
  validates :token, presence: true, uniqueness: true
  validates :expires_at, presence: true
  validate :expires_in_future, on: :create

  before_validation :normalize_email
  before_validation :generate_token, on: :create
  before_create :generate_token

  scope :pending, -> { where(accepted_at: nil).where("expires_at > ?", Time.current) }
  scope :accepted, -> { where.not(accepted_at: nil) }
  scope :expired, -> { where("expires_at <= ?", Time.current) }

  def self.digest_token(raw)
    Digest::SHA256.hexdigest(raw.to_s)
  end

  def self.find_by_raw_token(raw)
    return nil if raw.blank?

    find_by(token: digest_token(raw))
  end

  def accepted?
    accepted_at.present?
  end

  def expired?
    expires_at <= Time.current
  end

  private

  def normalize_email
    self.email = email.to_s.strip.downcase if email.present?
  end

  def generate_token
    return if token.present?

    @raw_token = SecureRandom.urlsafe_base64(32)
    self.token = self.class.digest_token(@raw_token)
  end

  def expires_in_future
    return if expires_at.blank? || expires_at > Time.current

    errors.add(:expires_at, "debe ser una fecha futura")
  end
end
