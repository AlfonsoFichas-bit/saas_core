# frozen_string_literal: true

class Auth::SessionsController < ApplicationController
  skip_before_action :authenticate_via_jwt, only: [:login, :refresh]
  skip_before_action :require_authentication, only: [:login, :refresh]

  def login
    email = params[:email].to_s.strip.downcase
    user = User.find_by(email: email)

    if user&.authenticate(params[:password])
      if user.locked?
        AuditLog.log!(
          action: "failed_login",
          actor: user,
          organization: single_active_membership(user)&.organization,
          metadata: {
            resource_type: "User",
            resource_id: user.id,
            email: user.email,
            ip: request.ip,
            reason: "account_locked"
          }
        )
        render_error("Invalid credentials", status: :unauthorized, code: "invalid_credentials")
        return
      end

      unless user.email_verified
        AuditLog.log!(
          action: "failed_login",
          actor: user,
          organization: single_active_membership(user)&.organization,
          metadata: {
            resource_type: "User",
            resource_id: user.id,
            email: user.email,
            ip: request.ip,
            reason: "email_not_verified"
          }
        )
        render_error("Invalid credentials", status: :unauthorized, code: "invalid_credentials")
        return
      end

      user.reset_failed_attempts!

      org_context = resolve_organization_context(user, requested_organization_id)
      if org_context[:invalid]
        render_error("No active organization membership", status: :forbidden, code: "organization_membership_invalid")
        return
      end

      membership = org_context[:membership]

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
        organization_id: membership&.organization_id,
        organization_selection_required: org_context[:selection_required]
      }
    else
      if user
        was_locked = user.locked?
        user.increment_failed_attempts!

        if user.locked? && !was_locked
          unlock_token = user.generate_unlock_token!
          AuthenticationMailer.unlock_account(user: user, token: unlock_token).deliver_later

          AuditLog.log!(
            action: "account_locked",
            actor: user,
            organization: single_active_membership(user)&.organization,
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

      render_error("Invalid credentials", status: :unauthorized, code: "invalid_credentials")
    end
  end

  def refresh
    refresh_token = params[:refresh_token].presence

    unless refresh_token
      render_error("refresh_token required", status: :unprocessable_entity, code: "refresh_token_required")
      return
    end

    stored_token = RefreshToken.find_by_token(refresh_token)

    unless stored_token&.active?
      render_error("Invalid or expired refresh token", status: :unauthorized, code: "invalid_refresh_token")
      return
    end

    user = stored_token.user

    if user.locked? || !user.email_verified
      AuditLog.log!(
        action: "failed_refresh",
        actor: user,
        organization: single_active_membership(user)&.organization,
        metadata: {
          resource_type: "User",
          resource_id: user.id,
          ip: request.ip,
          reason: user.locked? ? "account_locked" : "email_not_verified"
        }
      )
      render_error("Invalid or expired refresh token", status: :unauthorized, code: "invalid_refresh_token")
      return
    end

    org_context = resolve_organization_context(user, requested_organization_id)
    if org_context[:invalid]
      render_error("User has no active organization membership", status: :forbidden, code: "organization_membership_invalid")
      return
    end

    membership = org_context[:membership]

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
      organization_id: membership&.organization_id,
      organization_selection_required: org_context[:selection_required]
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

  def requested_organization_id
    params[:organization_id].presence || request.headers["X-Organization-Id"].presence
  end

  def active_memberships_scope(user)
    user.memberships.active.joins(:organization).merge(Organization.active)
  end

  def single_active_membership(user)
    memberships = active_memberships_scope(user).order(:created_at).limit(2).to_a
    memberships.size == 1 ? memberships.first : nil
  end

  def resolve_organization_context(user, requested_org_id)
    scope = active_memberships_scope(user)

    if requested_org_id.present?
      membership = scope.find_by(organization_id: requested_org_id)
      return { membership: nil, selection_required: false, invalid: true } if membership.nil?

      return { membership: membership, selection_required: false, invalid: false }
    end

    memberships = scope.order(:created_at).limit(2).to_a
    case memberships.size
    when 0
      { membership: nil, selection_required: false, invalid: false }
    when 1
      { membership: memberships.first, selection_required: false, invalid: false }
    else
      { membership: nil, selection_required: true, invalid: false }
    end
  end
end
