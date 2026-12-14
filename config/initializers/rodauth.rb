# frozen_string_literal: true

require "rodauth"
require "pwned"

# Rodauth configuration shared between initializer and app class
module RodauthConfig
  JWT_SECRET_KEY = ENV.fetch("JWT_SECRET_KEY") { Rails.application.secret_key_base[0, 64] }
  JWT_ACCESS_TOKEN_TTL = ENV.fetch("JWT_ACCESS_TOKEN_TTL", 15).to_i.minutes
  JWT_REFRESH_TOKEN_TTL = ENV.fetch("JWT_REFRESH_TOKEN_TTL", 30).to_i.days

  PASSWORD_MIN_LENGTH = ENV.fetch("PASSWORD_MIN_LENGTH", 12).to_i
  LOCKOUT_MAX_ATTEMPTS = ENV.fetch("LOCKOUT_MAX_ATTEMPTS", 5).to_i
  LOCKOUT_DURATION_MINUTES = ENV.fetch("LOCKOUT_DURATION_MINUTES", 30).to_i

  DEFAULT_FROM_EMAIL = ENV.fetch("DEFAULT_FROM_EMAIL", "no-reply@example.com")
end
