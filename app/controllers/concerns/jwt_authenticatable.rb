# frozen_string_literal: true

require "jwt"

module JwtAuthenticatable
  extend ActiveSupport::Concern

  included do
    before_action :authenticate_via_jwt
  end

  private

  def authenticate_via_jwt
    token = extract_token_from_header
    return if token.nil?

    payload = decode_token(token)
    return if payload.nil?

    user = User.find_by(id: payload["sub"])
    return if user.nil?

    # Verify user still belongs to the organization in the token
    organization = Organization.find_by(id: payload["org"])
    if organization.nil? || !user.memberships.active.where(organization: organization).exists?
      render json: { error: "Organization membership invalid" }, status: :forbidden
      return
    end

    Current.user = user
    Current.organization = organization
  end

  def extract_token_from_header
    header = request.headers["Authorization"]
    return nil if header.nil? || !header.start_with?("Bearer ")

    header.split(" ").last
  end

  def decode_token(token)
    JWT.decode(
      token,
      RodauthConfig::JWT_SECRET_KEY,
      true,
      algorithm: "HS256"
    ).first
  rescue JWT::ExpiredSignature
    render json: { error: "Token expired" }, status: :unauthorized
    nil
  rescue JWT::DecodeError
    render json: { error: "Invalid token" }, status: :unauthorized
    nil
  end
end
