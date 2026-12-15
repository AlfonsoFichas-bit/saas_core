# frozen_string_literal: true

class Auth::RegistrationsController < ApplicationController
  skip_before_action :authenticate_via_jwt
  skip_before_action :require_authentication

  def create
    user = User.new(
      email: params[:email].to_s.strip.downcase,
      password: params[:password]
    )

    if user.save
      verification_token = user.generate_email_verification_token!
      AuthenticationMailer.verify_email(user: user, token: verification_token).deliver_later

      AuditLog.log!(
        action: "create",
        actor: user,
        organization: nil,
        metadata: {
          resource_type: "User",
          resource_id: user.id,
          email: user.email,
          ip: request.ip
        }
      )

      render json: {
        message: "Registration successful. Please verify your email.",
        user_id: user.id,
        email: user.email
      }, status: :created
    else
      render_validation_errors(user)
    end
  end
end
