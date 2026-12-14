# frozen_string_literal: true

class Auth::PasswordsController < ApplicationController
  skip_before_action :authenticate_via_jwt, only: [:forgot, :reset]
  skip_before_action :require_authentication, only: [:forgot, :reset]

  def forgot
    user = User.find_by(email: params[:email].to_s.downcase)

    if user
      reset_token = SecureRandom.urlsafe_base64(32)
      user.update!(
        password_reset_token: reset_token,
        password_reset_sent_at: Time.current,
      )

      # Enviar email de restablecimiento
      AuthenticationMailer.reset_password(user:, token: reset_token).deliver_now

      render json: {
        message: "If the email exists, a reset link has been sent",
      }
    else
      # Don't reveal whether email exists
      render json: { message: "If the email exists, a reset link has been sent" }
    end
  end

  def reset
    token = params[:reset_token]
    user = User.find_by(password_reset_token: token)

    unless user && user.password_reset_sent_at && user.password_reset_sent_at > 2.hours.ago
      render json: { error: "Invalid or expired reset token" }, status: :unprocessable_entity
      return
    end

    new_password = params[:password]
    new_password_confirmation = params[:password_confirmation]

    unless new_password && new_password.length >= RodauthConfig::PASSWORD_MIN_LENGTH
      render json: { error: "Password too short" }, status: :unprocessable_entity
      return
    end

    if new_password != new_password_confirmation
      render json: { error: "Password confirmation doesn't match Password" }, status: :unprocessable_entity
      return
    end

    user.update!(
      password: new_password,
      password_confirmation: new_password_confirmation,
      password_reset_token: nil,
      password_reset_sent_at: nil,
      last_password_change_at: Time.current,
    )

    # Add old password to history (would need to capture before update)
    # Audit log
    audit_log!(
      action: "password_reset_completed",
      actor: user,
      organization: user.memberships.active.first&.organization,
      metadata: {
        resource_type: "User",
        resource_id: user.id,
        action: "reset",
        ip: request.ip,
      }
    )

    render json: { message: "Password reset successful" }
  end

  private

  def audit_log!(action:, actor:, organization:, metadata: {})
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
