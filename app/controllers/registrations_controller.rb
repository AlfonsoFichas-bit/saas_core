class RegistrationsController < ApplicationController
  skip_before_action :require_authentication, only: [:create]
  skip_before_action :set_current_organization, only: [:create]
  skip_before_action :set_audit_actor, only: [:create]
  skip_after_action :reset_audit_context, only: [:create]

  def create
    user = User.new(email: params[:email].to_s.downcase, password: params[:password])
    if user.save
      session[:user_id] = user.id
      render json: { id: user.id, email: user.email }, status: :created
    else
      render json: { errors: user.errors.full_messages }, status: :unprocessable_entity
    end
  end
end
