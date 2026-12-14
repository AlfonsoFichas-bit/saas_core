class SessionsController < ApplicationController
  skip_before_action :require_authentication, only: [:create]
  skip_before_action :set_current_organization, only: [:create, :destroy]
  skip_before_action :set_audit_actor, only: [:create, :destroy]
  skip_after_action :reset_audit_context, only: [:create, :destroy]

  def create
    user = User.find_by(email: params[:email].to_s.downcase)
    if user&.authenticate(params[:password])
      session[:user_id] = user.id
      render json: { id: user.id, email: user.email }, status: :ok
    else
      render json: { error: "credenciales inválidas" }, status: :unauthorized
    end
  end

  def destroy
    session[:user_id] = nil
    session[:organization_id] = nil
    head :no_content
  end
end
