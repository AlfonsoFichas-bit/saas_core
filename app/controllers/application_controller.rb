# frozen_string_literal: true

class ApplicationController < ActionController::API
  include JwtAuthenticatable

  before_action :require_authentication
  around_action :with_audit_context

  private

  def current_user
    Current.user
  end

  def require_authentication
    return if performed?
    return if current_user.present?

    render_error("no autenticado", status: :unauthorized, code: "unauthenticated")
  end

  def require_current_organization
    return if performed?
    return if Current.organization.present?

    render_error("se requiere una organización activa", status: :forbidden, code: "organization_required")
  end

  def render_error(message, status:, code: nil, errors: nil)
    payload = { error: message }
    payload[:code] = code if code.present?
    payload[:errors] = errors if errors.present?
    render json: payload, status: status
  end

  def render_validation_errors(record)
    messages = record.errors.full_messages
    render_error(messages.first || "Validation failed", status: :unprocessable_entity, code: "validation_error", errors: messages)
  end

  def with_audit_context
    AuditLog.set_context(actor: current_user, organization: Current.organization)
    yield
  ensure
    AuditLog.reset_context!
  end
end
