# frozen_string_literal: true

class Auth::RegistrationsController < ApplicationController
  skip_before_action :authenticate_via_jwt
  skip_before_action :require_authentication

  def create
    # Rate limiting manual por IP
    ip = request.ip
    key = "register_attempts:#{ip}"
    attempts = Rails.cache.read(key) || 0

    if attempts >= 3
      render json: { error: "Demasiados registros. Inténtelo de nuevo más tarde." }, status: :too_many_requests
      return
    end

    user = User.new(
      email: params[:email].to_s.downcase,
      password: params[:password],
    )

    if user.save
      # Incrementar contador de intentos de registro
      Rails.cache.write(key, attempts + 1, expires_in: 1.hour)
      # Generar email verification token
      verification_token = SecureRandom.urlsafe_base64(32)
      user.update!(
        email_verification_token: verification_token,
        email_verification_sent_at: Time.current,
      )

      # Enviar email de verificación
      AuthenticationMailer.verify_email(user:, token: verification_token).deliver_now

      # Audit log
      audit_log!(
        action: "create",
        actor: user,
        organization: user.memberships.active.first&.organization,
        metadata: {
          resource_type: "User",
          resource_id: user.id,
          email: user.email,
          ip: request.ip,
        }
      )

      render json: {
        message: "Registration successful. Please verify your email.",
        user_id: user.id,
        email: user.email,
        verification_token: verification_token,
      }, status: :created
    else
      render json: { errors: user.errors.full_messages }, status: :unprocessable_entity
    end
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
