class User < ApplicationRecord
  has_secure_password

  has_many :memberships, dependent: :destroy
  has_many :organizations, through: :memberships
  has_many :invitations_sent, class_name: "Invitation", foreign_key: "invited_by_id", dependent: :nullify
  has_many :password_histories, dependent: :destroy

  validates :email, presence: true, uniqueness: { case_sensitive: false }
  validates :password, presence: true, on: :create

  validate :password_complexity, if: :password_required?
  validate :password_not_recently_used, if: :password_required?

  def active_memberships
    memberships.active
  end

  def membership_for(organization)
    memberships.find_by(organization: organization)
  end

  def locked?
    locked_at.present?
  end

  def lock_account!
    update!(locked_at: Time.current)
  end

  def unlock_account!
    update!(locked_at: nil, failed_login_attempts: 0)
  end

  def increment_failed_attempts!
    increment!(:failed_login_attempts)
    if failed_login_attempts >= RodauthConfig::LOCKOUT_MAX_ATTEMPTS
      lock_account!
    end
  end

  def reset_failed_attempts!
    update!(failed_login_attempts: 0, locked_at: nil)
  end

  private

  def password_required?
    new_record? || password.present?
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
    return if password.blank?

    recent_digests = password_histories.order(created_at: :desc).limit(5).pluck(:password_digest)
    if recent_digests.any? { |digest| BCrypt::Password.new(digest) == password }
      errors.add(:password, "no se puede reutilizar una contraseña reciente")
    end
  end
end
