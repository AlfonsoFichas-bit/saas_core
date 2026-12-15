# frozen_string_literal: true

class Auth::PasswordsController < ApplicationController
  skip_before_action :authenticate_via_jwt, only: [:forgot, :reset]
  skip_before_action :require_authentication, only: [:forgot, :reset]

  def forgot
    user = User.find_by(email: params[:email].to_s.strip.downcase)

    if user
      reset_token = user.generate_password_reset_token!
      AuthenticationMailer.reset_password(user: user, token: reset_token).deliver_later
    end

    render json: { message: "If the email exists, a reset link has been sent" }
  end

  def reset
    token = params[:reset_token].presence || params[:token].presence
    user = User.find_by_password_reset_token(token)

    unless user && user.password_reset_sent_at.present? && user.password_reset_sent_at > 2.hours.ago
      render_error("Invalid or expired reset token", status: :unprocessable_entity, code: "invalid_reset_token")
      return
    end

    new_password = params[:password]
    new_password_confirmation = params[:password_confirmation]

    if new_password.blank?
      render_error("Password can't be blank", status: :unprocessable_entity, code: "validation_error", errors: ["Password can't be blank"])
      return
    end

    if new_password != new_password_confirmation
      render_error("Password confirmation doesn't match Password", status: :unprocessable_entity, code: "password_mismatch")
      return
    end

    user.assign_attributes(
      password: new_password,
      password_confirmation: new_password_confirmation,
      password_reset_token: nil,
      password_reset_sent_at: nil,
      last_password_change_at: Time.current
    )

    saved = false
    ActiveRecord::Base.transaction do
      if user.save
        user.revoke_all_refresh_tokens!
        saved = true
      end
    end

    unless saved
      render_validation_errors(user)
      return
    end

    AuditLog.log!(
      action: "password_reset_completed",
      actor: user,
      organization: user.memberships.active.joins(:organization).merge(Organization.active).order(:created_at).first&.organization,
      metadata: {
        resource_type: "User",
        resource_id: user.id,
        ip: request.ip
      }
    )

    render json: { message: "Password reset successful" }
  end

  def update
    unless current_user.authenticate(params[:current_password].to_s)
      render_error("Current password is incorrect", status: :unauthorized, code: "invalid_current_password")
      return
    end

    new_password = params[:password]
    new_password_confirmation = params[:password_confirmation]

    if new_password.blank?
      render_error("Password can't be blank", status: :unprocessable_entity, code: "validation_error", errors: ["Password can't be blank"])
      return
    end

    if new_password != new_password_confirmation
      render_error("Password confirmation doesn't match Password", status: :unprocessable_entity, code: "password_mismatch")
      return
    end

    current_user.assign_attributes(
      password: new_password,
      password_confirmation: new_password_confirmation,
      last_password_change_at: Time.current
    )

    saved = false
    ActiveRecord::Base.transaction do
      if current_user.save
        current_user.revoke_all_refresh_tokens!
        saved = true
      end
    end

    unless saved
      render_validation_errors(current_user)
      return
    end

    AuditLog.log!(
      action: "password_changed",
      actor: current_user,
      organization: Current.organization,
      metadata: {
        resource_type: "User",
        resource_id: current_user.id,
        ip: request.ip
      }
    )

    render json: { message: "Password updated successfully" }
  end
end
