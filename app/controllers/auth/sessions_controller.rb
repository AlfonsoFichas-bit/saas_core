# frozen_string_literal: true

class Auth::SessionsController < ApplicationController
  skip_before_action :authenticate_via_jwt, only: [:login, :refresh]
  skip_before_action :require_authentication, only: [:login, :refresh]

  def login
    email = params[:email].to_s.strip.downcase
    user = User.find_by(email: email)

    if user&.authenticate(params[:password])
      if user.locked?
        render json: { error: "Account locked" }, status: :forbidden
        return
      end

      unless user.email_verified
        render json: { error: "Email verification required" }, status: :forbidden
        return
      end

      user.reset_failed_attempts!

      membership = resolve_membership(user, params[:organization_id])
      if params[:organization_id].present? && membership.nil?
        render json: { error: "No active organization membership" }, status: :forbidden
        return
      end

      refresh_token = RefreshToken.create_for_user(
        user: user,
        user_agent: request.user_agent,
        ip_address: request.ip
      )

      access_token = JwtAuthenticatable.encode_access_token(
        user: user,
        organization_id: membership&.organization_id
      )

      AuditLog.log!(
        action: "login",
        actor: user,
        organization: membership&.organization,
        metadata: {
          resource_type: "User",
          resource_id: user.id,
          email: user.email,
          ip: request.ip
        }
      )

      render json: {
        access_token: access_token,
        refresh_token: refresh_token,
        expires_in: RodauthConfig::JWT_ACCESS_TOKEN_TTL.to_i,
        organization_id: membership&.organization_id
      }
    else
      if user
        user.increment_failed_attempts!

        if user.locked?
          unlock_token = user.generate_unlock_token!
          AuthenticationMailer.unlock_account(user: user, token: unlock_token).deliver_later

          AuditLog.log!(
            action: "account_locked",
            actor: user,
            organization: default_active_membership(user)&.organization,
            metadata: {
              resource_type: "User",
              resource_id: user.id,
              email: user.email,
              ip: request.ip,
              failed_attempts: user.failed_login_attempts
            }
          )
        end
      end

      AuditLog.log!(
        action: "failed_login",
        actor: user,
        metadata: {
          resource_type: "User",
          email: email,
          ip: request.ip,
          reason: "invalid_credentials"
        }
      )

      render json: { error: "Invalid credentials" }, status: :unauthorized
    end
  end

  def refresh
    refresh_token = params[:refresh_token].presence

    unless refresh_token
      render json: { error: "refresh_token required" }, status: :unprocessable_entity
      return
    end

    stored_token = RefreshToken.find_by_token(refresh_token)

    unless stored_token&.active?
      render json: { error: "Invalid or expired refresh token" }, status: :unauthorized
      return
    end

    user = stored_token.user

    if user.locked?
      render json: { error: "Account locked" }, status: :forbidden
      return
    end

    membership = resolve_membership(user, params[:organization_id])
    if params[:organization_id].present? && membership.nil?
      render json: { error: "User has no active organization membership" }, status: :forbidden
      return
    end

    new_token = nil
    ActiveRecord::Base.transaction do
      stored_token.revoke!
      new_token = RefreshToken.create_for_user(
        user: user,
        user_agent: request.user_agent,
        ip_address: request.ip
      )
    end

    access_token = JwtAuthenticatable.encode_access_token(
      user: user,
      organization_id: membership&.organization_id
    )

    AuditLog.log!(
      action: "token_refreshed",
      actor: user,
      organization: membership&.organization,
      metadata: {
        resource_type: "User",
        resource_id: user.id,
        ip: request.ip
      }
    )

    render json: {
      access_token: access_token,
      refresh_token: new_token,
      expires_in: RodauthConfig::JWT_ACCESS_TOKEN_TTL.to_i,
      organization_id: membership&.organization_id
    }
  end

  def logout
    refresh_token = params[:refresh_token].presence

    if refresh_token
      stored_token = RefreshToken.find_by_token(refresh_token)
      if stored_token && stored_token.user_id == Current.user.id && !stored_token.revoked?
        stored_token.revoke!
      end
    end

    AuditLog.log!(
      action: "token_revoked",
      actor: Current.user,
      organization: Current.organization,
      metadata: {
        resource_type: "User",
        resource_id: Current.user.id,
        reason: "logout",
        ip: request.ip
      }
    )

    head :no_content
  end

  private

  def default_active_membership(user)
    user.memberships.active.joins(:organization).merge(Organization.active).order(:created_at).first
  end

  def resolve_membership(user, requested_org_id)
    scope = user.memberships.active.joins(:organization).merge(Organization.active)
    if requested_org_id.present?
      scope.find_by(organization_id: requested_org_id)
    else
      scope.order(:created_at).first
    end
  end
end
