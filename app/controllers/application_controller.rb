class ApplicationController < ActionController::API
  include JwtAuthenticatable

  before_action :require_authentication
  before_action :set_current_organization
  before_action :set_audit_actor
  after_action :reset_audit_context

  private

  def current_user
    @current_user ||= Current.user || User.find_by(id: session[:user_id]) if session[:user_id] || Current.user
  end

  def require_authentication
    render json: { error: "no autenticado" }, status: :unauthorized unless current_user
  end

  def set_current_organization
    if Current.organization
      # JWT already set the organization
      return
    end

    if session[:organization_id]
      membership = current_user.memberships.active.find_by(organization_id: session[:organization_id])
      if membership
        Current.organization = membership.organization
      else
        session.delete(:organization_id)
        render json: { error: "no perteneces a esta organización" }, status: :forbidden
      end
    elsif current_user
      # Auto-select first organization of the user if no active one
      membership = current_user.memberships.active.first
      if membership
        Current.organization = membership.organization
        session[:organization_id] = membership.organization_id
      end
    end
  end

  def set_audit_actor
    Thread.current[:audit_actor] = current_user
    Thread.current[:audit_organization] = Current.organization if defined?(Current) && Current.respond_to?(:organization)
  end

  def reset_audit_context
    Thread.current[:audit_actor] = nil
    Thread.current[:audit_organization] = nil
  end
end
