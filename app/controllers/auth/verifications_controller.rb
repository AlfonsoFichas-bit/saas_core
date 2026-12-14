# frozen_string_literal: true

class Auth::VerificationsController < ApplicationController
  skip_before_action :authenticate_via_jwt, only: [:verify, :resend]
  skip_before_action :require_authentication, only: [:verify, :resend]

  def verify
    token = params[:verification_token]
    user = User.find_by(email_verification_token: token)

    unless user && user.email_verification_sent_at && user.email_verification_sent_at > 24.hours.ago
      render json: { error: "Invalid or expired verification token" }, status: :unprocessable_entity
      return
    end

    user.update!(
      email_verified: true,
      email_verification_token: nil,
      email_verification_sent_at: nil,
    )

    # Audit log
    audit_log!(
      action: "email_verified",
      actor: user,
      organization: user.memberships.active.first&.organization,
      metadata: {
        resource_type: "User",
        resource_id: user.id,
        email: user.email,
        ip: request.ip,
      }
    )

    render json: { message: "Email verified successfully" }
  end

  def resend
    user = User.find_by(email: params[:email].to_s.downcase)

    unless user && !user.email_verified
      render json: { error: "User not found or already verified" }, status: :unprocessable_entity
      return
    end

    verification_token = SecureRandom.urlsafe_base64(32)
    user.update!(
      email_verification_token: verification_token,
      email_verification_sent_at: Time.current,
    )

    # Enviar email de verificación
    AuthenticationMailer.resend_verification(user:, token: verification_token).deliver_now

    render json: {
      message: "Verification email resent",
    }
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
