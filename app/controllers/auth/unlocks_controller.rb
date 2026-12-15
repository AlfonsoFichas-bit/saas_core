# frozen_string_literal: true

class Auth::UnlocksController < ApplicationController
  skip_before_action :authenticate_via_jwt, only: [:unlock]
  skip_before_action :require_authentication, only: [:unlock]

  def unlock
    token = params[:unlock_token].presence || params[:token].presence
    user = User.find_by_unlock_token(token)

    unless user && user.locked? && user.unlock_sent_at.present? && user.unlock_sent_at > 24.hours.ago
      render json: { error: "Invalid or expired unlock token" }, status: :unprocessable_entity
      return
    end

    user.unlock_account!

    AuditLog.log!(
      action: "account_unlocked",
      actor: user,
      organization: user.memberships.active.joins(:organization).merge(Organization.active).order(:created_at).first&.organization,
      metadata: {
        resource_type: "User",
        resource_id: user.id,
        unlock_method: "email_link",
        ip: request.ip
      }
    )

    render json: { message: "Account unlocked successfully" }
  end
end
