# frozen_string_literal: true

require "jwt"

module JwtAuthenticatable
  extend ActiveSupport::Concern

  included do
    before_action :authenticate_via_jwt
  end

  def self.encode_access_token(user:, organization_id: nil)
    payload = {
      sub: user.id,
      org: organization_id,
      iat: Time.current.to_i,
      exp: RodauthConfig::JWT_ACCESS_TOKEN_TTL.from_now.to_i,
      jti: SecureRandom.uuid
    }

    JWT.encode(payload, RodauthConfig::JWT_SECRET_KEY, "HS256")
  end

  private

  def authenticate_via_jwt
    Current.user = nil
    Current.organization = nil

    token = extract_token_from_header
    return if token.nil?

    payload = decode_token(token)
    return if payload.nil?

    user = User.find_by(id: payload["sub"])
    if user.nil?
      render_error("Invalid token", status: :unauthorized, code: "invalid_token")
      return
    end

    target_org_id = request.headers["X-Organization-Id"].presence || payload["org"]
    organization = nil

    if target_org_id.present?
      organization = Organization.active.find_by(id: target_org_id)
      unless organization && user.memberships.active.exists?(organization: organization)
        render_error("Organization membership invalid", status: :forbidden, code: "organization_membership_invalid")
        return
      end
    end

    Current.user = user
    Current.organization = organization
    request.env["current_user"] = user
  end

  def extract_token_from_header
    header = request.headers["Authorization"]
    return nil if header.nil? || !header.start_with?("Bearer ")

    header.split(" ", 2).last.presence
  end

  def decode_token(token)
    JWT.decode(
      token,
      RodauthConfig::JWT_SECRET_KEY,
      true,
      algorithm: "HS256"
    ).first
  rescue JWT::ExpiredSignature
    render_error("Token expired", status: :unauthorized, code: "token_expired")
    nil
  rescue JWT::DecodeError
    render_error("Invalid token", status: :unauthorized, code: "invalid_token")
    nil
  end
end
