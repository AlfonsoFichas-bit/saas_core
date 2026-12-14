# frozen_string_literal: true

class Auth::SessionsController < ApplicationController
  skip_before_action :authenticate_via_jwt, only: [:login, :refresh]
  skip_before_action :require_authentication, only: [:login, :refresh]

  def login
    user = User.find_by(email: params[:email].to_s.downcase)

    # Rate limiting manual por IP
    ip = request.ip
    key = "login_attempts:#{ip}"
    attempts = Rails.cache.read(key) || 0

    if attempts >= RodauthConfig::LOCKOUT_MAX_ATTEMPTS
      render json: { error: "Demasiados intentos. Inténtelo de nuevo más tarde." }, status: :too_many_requests
      return
    end

    if user&.authenticate(params[:password])
      # Verificar si la cuenta está bloqueada ANTES de resetear intentos
      if user.locked?
        render json: { error: "Account locked" }, status: :forbidden
        return
      end

      unless user.email_verified
        render json: { error: "Email verification required" }, status: :forbidden
        return
      end

      # Resetear intentos fallidos en éxito
      user.reset_failed_attempts!

      # Obtener membresía activa para organización
      membership = user.memberships.active.first
      unless membership
        render json: { error: "No active organization membership" }, status: :forbidden
        return
      end

      # Crear refresh token
      refresh_token = RefreshToken.create_for_user(
        user: user,
        user_agent: request.user_agent,
        ip_address: request.ip
      )

      # Generar JWT access token
      payload = {
        sub: user.id,
        org: membership.organization_id,
        iat: Time.current.to_i,
        exp: RodauthConfig::JWT_ACCESS_TOKEN_TTL.from_now.to_i,
        jti: SecureRandom.uuid,
      }

      access_token = JWT.encode(payload, RodauthConfig::JWT_SECRET_KEY, "HS256")

      # Audit log
      audit_log!(
        action: "login",
        actor: user,
        organization: membership.organization,
        metadata: {
          resource_type: "User",
          resource_id: user.id,
          email: user.email,
          ip: request.ip,
        }
      )

      render json: {
        access_token: access_token,
        refresh_token: refresh_token,
        expires_in: RodauthConfig::JWT_ACCESS_TOKEN_TTL.to_i,
      }
    else
      # Incrementar intentos fallidos
      if user
        user.increment_failed_attempts!
        Rails.cache.write(key, user.failed_login_attempts, expires_in: 15.minutes)

        if user.locked?
          unlock_token = SecureRandom.urlsafe_base64(32)
          user.update!(
            unlock_token: unlock_token,
            unlock_sent_at: Time.current,
          )

          # Enviar email de desbloqueo
          AuthenticationMailer.unlock_account(user:, token: unlock_token).deliver_now

          audit_log!(
            action: "account_locked",
            actor: user,
            organization: user.memberships.active.first&.organization,
            metadata: {
              resource_type: "User",
              resource_id: user.id,
              email: user.email,
              ip: request.ip,
              failed_attempts: user.failed_login_attempts,
            }
          )
        end
      end

      # Audit log para intento fallido
      audit_log!(
        action: "failed_login",
        metadata: {
          resource_type: "User",
          email: params[:email],
          ip: request.ip,
          reason: "invalid_credentials",
        }
      )

      render json: { error: "Invalid credentials" }, status: :unauthorized
    end
  end

  def refresh
    refresh_token = params[:refresh_token]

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

    unless user.memberships.active.exists?
      render json: { error: "User has no active organization membership" }, status: :forbidden
      return
    end

    membership = user.memberships.active.first

    # Rotate: revoke old token, create new one
    stored_token.revoke!

    new_token = RefreshToken.create_for_user(
      user: user,
      user_agent: request.user_agent,
      ip_address: request.ip
    )

    # Generate new JWT access token
    payload = {
      sub: user.id,
      org: membership.organization_id,
      iat: Time.current.to_i,
      exp: RodauthConfig::JWT_ACCESS_TOKEN_TTL.from_now.to_i,
      jti: SecureRandom.uuid,
    }

    access_token = JWT.encode(payload, RodauthConfig::JWT_SECRET_KEY, "HS256")

    # Audit log
    audit_log!(
      action: "token_refreshed",
      actor: user,
      organization: membership.organization,
      metadata: {
        resource_type: "User",
        resource_id: user.id,
        action: "refresh",
        ip: request.ip,
      }
    )

    render json: {
      access_token: access_token,
      refresh_token: new_token,
      expires_in: RodauthConfig::JWT_ACCESS_TOKEN_TTL.to_i,
    }
  end

  def logout
    refresh_token = params[:refresh_token]

    if refresh_token
      stored_token = RefreshToken.find_by_token(refresh_token)
      stored_token&.revoke!
    end

    # Audit log
    if Current.user
      audit_log!(
        action: "token_revoked",
        actor: Current.user,
        organization: Current.organization,
        metadata: {
          resource_type: "User",
          resource_id: Current.user.id,
          reason: "logout",
          ip: request.ip,
        }
      )
    end

    head :no_content
  end

  private

  def audit_log!(action:, actor: nil, organization: nil, metadata: {})
    AuditLog.create!(
      actor: actor,
      organization: organization,
      action: action,
      metadata: metadata,
    )
  rescue => e
    Rails.logger.error("Audit log failed: #{e.message}")
  end
end
