# frozen_string_literal: true

class Auth::UnlocksController < ApplicationController
  skip_before_action :authenticate_via_jwt, only: [:unlock]
  skip_before_action :require_authentication, only: [:unlock]

  def unlock
    token = params[:unlock_token]
    user = User.find_by(unlock_token: token)

    unless user && user.locked? && user.unlock_sent_at&.> (24.hours.ago)
      render json: { error: "Invalid or expired unlock token" }, status: :unprocessable_entity
      return
    end

    user.update!(
      locked_at: nil,
      failed_login_attempts: 0,
      unlock_token: nil,
      unlock_sent_at: nil,
    )

    # Audit log
    audit_log!(
      action: "account_unlocked",
      actor: user,
      organization: user.memberships.active.first&.organization,
      metadata: {
        resource_type: "User",
        resource_id: user.id,
        unlock_method: "email_link",
        ip: request.ip,
      }
    )

    render json: { message: "Account unlocked successfully" }
  end
end
