# frozen_string_literal: true

class Auth::VerificationsController < ApplicationController
  skip_before_action :authenticate_via_jwt, only: [:verify, :resend]
  skip_before_action :require_authentication, only: [:verify, :resend]

  def verify
    token = params[:verification_token].presence || params[:token].presence
    user = User.find_by_verification_token(token)

    unless user && user.email_verification_sent_at.present? && user.email_verification_sent_at > 24.hours.ago
      render json: { error: "Invalid or expired verification token" }, status: :unprocessable_entity
      return
    end

    user.update!(
      email_verified: true,
      email_verification_token: nil,
      email_verification_sent_at: nil
    )

    AuditLog.log!(
      action: "email_verified",
      actor: user,
      organization: user.memberships.active.joins(:organization).merge(Organization.active).order(:created_at).first&.organization,
      metadata: {
        resource_type: "User",
        resource_id: user.id,
        email: user.email,
        ip: request.ip
      }
    )

    render json: { message: "Email verified successfully" }
  end

  def resend
    user = User.find_by(email: params[:email].to_s.strip.downcase)

    if user && !user.email_verified
      verification_token = user.generate_email_verification_token!
      AuthenticationMailer.resend_verification(user: user, token: verification_token).deliver_later
    end

    render json: { message: "If the email exists and is unverified, a verification email has been sent" }
  end
end
