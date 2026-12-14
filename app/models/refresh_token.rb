# frozen_string_literal: true

require "digest"

class RefreshToken < ApplicationRecord
  belongs_to :user

  before_validation :set_jti, on: :create
  before_validation :set_expires_at, on: :create
  before_validation :set_token_digest, on: :create

  validates :token_digest, presence: true, uniqueness: true
  validates :jti, presence: true, uniqueness: true
  validates :expires_at, presence: true

  scope :active, -> { where(revoked_at: nil).where("expires_at > ?", Time.current) }
  scope :revoked, -> { where.not(revoked_at: nil) }
  scope :expired, -> { where("expires_at <= ?", Time.current) }

  def self.create_for_user(user:, user_agent: nil, ip_address: nil)
    raw_token = SecureRandom.urlsafe_base64(48)

    create!(
      user: user,
      token_digest: Digest::SHA256.hexdigest(raw_token),
      jti: SecureRandom.uuid,
      expires_at: RodauthConfig::JWT_REFRESH_TOKEN_TTL.from_now,
      user_agent: user_agent,
      ip_address: ip_address
    )

    raw_token
  end

  def active?
    !revoked? && !expired?
  end

  def revoked?
    revoked_at.present?
  end

  def expired?
    expires_at <= Time.current
  end

  def revoke!
    update!(revoked_at: Time.current)
  end

  def self.find_by_token(raw_token)
    token_digest = Digest::SHA256.hexdigest(raw_token)
    find_by(token_digest: token_digest)
  end

  private

  def set_jti
    self.jti ||= SecureRandom.uuid
  end

  def set_expires_at
    self.expires_at ||= RodauthConfig::JWT_REFRESH_TOKEN_TTL.from_now
  end

  def set_token_digest
    self.token_digest ||= Digest::SHA256.hexdigest(SecureRandom.urlsafe_base64(48))
  end
end
