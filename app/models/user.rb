# frozen_string_literal: true

require "digest"

class User < ApplicationRecord
  has_secure_password

  has_many :memberships, dependent: :destroy
  has_many :organizations, through: :memberships
  has_many :invitations_sent, class_name: "Invitation", foreign_key: "invited_by_id", dependent: :nullify
  has_many :password_histories, dependent: :destroy
  has_many :refresh_tokens, dependent: :destroy

  before_validation :normalize_email

  validates :email, presence: true, uniqueness: { case_sensitive: false }
  validates :password, presence: true, on: :create

  validate :password_complexity, if: :password_required?
  validate :password_not_recently_used, if: :password_required?

  after_save :record_password_history, if: :saved_change_to_password_digest?

  def self.digest_token(raw_token)
    Digest::SHA256.hexdigest(raw_token.to_s)
  end

  def self.find_by_token_digest(column, raw_token)
    return nil if raw_token.blank?

    find_by(column => digest_token(raw_token))
  end

  def self.find_by_verification_token(raw_token)
    find_by_token_digest(:email_verification_token, raw_token)
  end

  def self.find_by_password_reset_token(raw_token)
    find_by_token_digest(:password_reset_token, raw_token)
  end

  def self.find_by_unlock_token(raw_token)
    find_by_token_digest(:unlock_token, raw_token)
  end

  def active_memberships
    memberships.active
  end

  def active_organizations
    organizations.active.merge(Membership.active)
  end

  def single_active_organization
    active = memberships.active.joins(:organization).merge(Organization.active).limit(2).to_a
    active.size == 1 ? active.first.organization : nil
  end

  def membership_for(organization)
    memberships.find_by(organization: organization)
  end

  def locked?
    locked_at.present? && locked_at > RodauthConfig::LOCKOUT_DURATION_MINUTES.minutes.ago
  end

  def lock_account!
    update!(locked_at: Time.current)
  end

  def unlock_account!
    update!(locked_at: nil, failed_login_attempts: 0, unlock_token: nil, unlock_sent_at: nil)
  end

  def increment_failed_attempts!
    if locked_at.present? && !locked?
      update!(failed_login_attempts: 1, locked_at: nil)
    else
      increment!(:failed_login_attempts)
    end

    lock_account! if failed_login_attempts >= RodauthConfig::LOCKOUT_MAX_ATTEMPTS
  end

  def reset_failed_attempts!
    update!(failed_login_attempts: 0, locked_at: nil)
  end

  def generate_email_verification_token!
    raw_token = SecureRandom.urlsafe_base64(32)
    update!(
      email_verification_token: self.class.digest_token(raw_token),
      email_verification_sent_at: Time.current
    )
    raw_token
  end

  def generate_password_reset_token!
    raw_token = SecureRandom.urlsafe_base64(32)
    update!(
      password_reset_token: self.class.digest_token(raw_token),
      password_reset_sent_at: Time.current
    )
    raw_token
  end

  def generate_unlock_token!
    raw_token = SecureRandom.urlsafe_base64(32)
    update!(
      unlock_token: self.class.digest_token(raw_token),
      unlock_sent_at: Time.current
    )
    raw_token
  end

  def revoke_all_refresh_tokens!
    refresh_tokens.active.update_all(revoked_at: Time.current)
  end

  private

  def normalize_email
    self.email = email.to_s.strip.downcase if email.present?
  end

  def password_required?
    new_record? || will_save_change_to_password_digest?
  end

  def password_complexity
    return if password.blank?

    errors.add(:password, "es demasiado corta (mínimo #{RodauthConfig::PASSWORD_MIN_LENGTH} caracteres)") if password.length < RodauthConfig::PASSWORD_MIN_LENGTH
    errors.add(:password, "debe incluir al menos una letra mayúscula") unless password.match?(/[A-Z]/)
    errors.add(:password, "debe incluir al menos una letra minúscula") unless password.match?(/[a-z]/)
    errors.add(:password, "debe incluir al menos un número") unless password.match?(/[0-9]/)
    errors.add(:password, "debe incluir al menos un carácter especial") unless password.match?(/[^A-Za-z0-9]/)
  end

  def password_not_recently_used
    return if password.blank? || new_record?

    recent_digests = password_histories
      .order(created_at: :desc, id: :desc)
      .limit(RodauthConfig::PASSWORD_HISTORY_COUNT)
      .pluck(:password_digest)

    if recent_digests.any? { |digest| BCrypt::Password.new(digest) == password }
      errors.add(:password, "no se puede reutilizar una contraseña reciente")
    end
  end

  def record_password_history
    return if password_digest.blank?

    password_histories.create!(password_digest: password_digest)
  end
end
