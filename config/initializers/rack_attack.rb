# frozen_string_literal: true

require "jwt"

class Rack::Attack
  def self.user_id_from_jwt(req)
    header = req.get_header("HTTP_AUTHORIZATION")
    return nil if header.nil? || !header.start_with?("Bearer ")

    token = header.split(" ", 2).last
    return nil if token.blank?

    payload = JWT.decode(token, RodauthConfig::JWT_SECRET_KEY, true, algorithm: "HS256").first
    payload["sub"]
  rescue JWT::DecodeError
    nil
  end

  # Auth endpoints - strict per-IP throttling
  throttle("auth/login", limit: ENV.fetch("RATE_LIMIT_LOGIN_PER_MINUTE", 5).to_i, period: 1.minute) do |req|
    req.ip if req.path == "/auth/login" && req.post?
  end

  throttle("auth/register", limit: ENV.fetch("RATE_LIMIT_REGISTER_PER_HOUR", 3).to_i, period: 1.hour) do |req|
    req.ip if req.path == "/auth/register" && req.post?
  end

  throttle("auth/refresh", limit: ENV.fetch("RATE_LIMIT_REFRESH_PER_MINUTE", 10).to_i, period: 1.minute) do |req|
    req.ip if req.path == "/auth/refresh" && req.post?
  end

  throttle("auth/forgot_password", limit: ENV.fetch("RATE_LIMIT_FORGOT_PASSWORD_PER_HOUR", 2).to_i, period: 1.hour) do |req|
    req.ip if req.path == "/auth/forgot_password" && req.post?
  end

  throttle("auth/reset_password", limit: ENV.fetch("RATE_LIMIT_FORGOT_PASSWORD_PER_HOUR", 5).to_i, period: 1.hour) do |req|
    req.ip if req.path == "/auth/reset_password" && req.post?
  end

  throttle("auth/unlock_account", limit: 5, period: 1.hour) do |req|
    req.ip if req.path == "/auth/unlock_account" && req.post?
  end

  throttle("auth/resend_verification", limit: 3, period: 1.hour) do |req|
    req.ip if req.path == "/auth/resend_verification" && req.post?
  end

  # Per-user authenticated limits (extracted directly from verified JWT before Rails runs)
  throttle("user/password_change", limit: 5, period: 1.hour) do |req|
    user_id_from_jwt(req) if req.path == "/auth/password" && req.patch?
  end

  throttle("user/invitation", limit: 10, period: 1.hour) do |req|
    user_id_from_jwt(req) if req.path.match?(%r{\A/organizations/\d+/invitations\z}) && req.post?
  end

  # Standard rate limit headers
  self.throttled_responder = lambda do |env|
    match_data = env["rack.attack.match_data"]
    retry_after = match_data[:period] if match_data

    [
      429,
      { "Content-Type" => "application/json", "Retry-After" => retry_after.to_s },
      [{ error: "Rate limit exceeded" }.to_json]
    ]
  end
end

Rails.application.config.middleware.use Rack::Attack

# Log rate limit exceeded events to audit log
ActiveSupport::Notifications.subscribe("throttle.rack_attack") do |*args|
  event = ActiveSupport::Notifications::Event.new(*args)
  payload = event.payload
  req = payload[:req]

  next unless req

  user_id = req.env["current_user"]&.id || Rack::Attack.user_id_from_jwt(req)
  user = user_id ? User.find_by(id: user_id) : nil
  organization = user&.memberships&.active&.joins(:organization)&.merge(Organization.active)&.order(:created_at)&.first&.organization

  AuditLog.log!(
    actor: user,
    organization: organization,
    action: "rate_limit_exceeded",
    metadata: {
      resource_type: "Request",
      endpoint: req.path,
      ip: req.ip,
      limit_type: payload[:discriminator]
    }
  )
rescue => e
  Rails.logger.error("Rate limit audit log failed: #{e.message}")
end
