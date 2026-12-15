# frozen_string_literal: true

# Authentication and security configuration (kept as RodauthConfig for compatibility)
module RodauthConfig
  def self.parse_duration(value, default_unit:, default_amount:)
    raw = value.to_s.strip
    return default_amount.public_send(default_unit) if raw.empty?

    if (match = raw.match(/\A(\d+)\s*([smhd])?\z/i))
      amount = match[1].to_i
      unit = case match[2]&.downcase
      when "s" then :seconds
      when "m" then :minutes
      when "h" then :hours
      when "d" then :days
      else default_unit
      end
      amount.public_send(unit)
    else
      default_amount.public_send(default_unit)
    end
  end

  JWT_SECRET_KEY = ENV.fetch("JWT_SECRET_KEY") { Rails.application.secret_key_base[0, 64] }
  JWT_ACCESS_TOKEN_TTL = parse_duration(ENV["JWT_ACCESS_TOKEN_TTL"], default_unit: :minutes, default_amount: 15)
  JWT_REFRESH_TOKEN_TTL = parse_duration(ENV["JWT_REFRESH_TOKEN_TTL"], default_unit: :days, default_amount: 30)

  PASSWORD_MIN_LENGTH = ENV.fetch("PASSWORD_MIN_LENGTH", 12).to_i
  PASSWORD_HISTORY_COUNT = ENV.fetch("PASSWORD_HISTORY_COUNT", 5).to_i
  LOCKOUT_MAX_ATTEMPTS = ENV.fetch("LOCKOUT_MAX_ATTEMPTS", 5).to_i
  LOCKOUT_DURATION_MINUTES = ENV.fetch("LOCKOUT_DURATION_MINUTES", 30).to_i

  DEFAULT_FROM_EMAIL = ENV.fetch("DEFAULT_FROM_EMAIL", "no-reply@example.com")
end
