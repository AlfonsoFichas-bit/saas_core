# frozen_string_literal: true

class ApplicationController < ActionController::API
  include JwtAuthenticatable

  rescue_from ActionDispatch::Http::Parameters::ParseError, with: :handle_invalid_json
  rescue_from ActionController::ParameterMissing, with: :handle_parameter_missing
  rescue_from ActiveRecord::RecordNotFound, with: :handle_record_not_found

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

  def authorize!(permission, membership: @current_membership, message: nil, code: nil)
    return true if membership&.can?(permission)

    required_roles = Permissions.roles_for(permission)
    default_message, default_code =
      if required_roles == ["owner"]
        ["se requiere ser owner", "owner_required"]
      elsif required_roles.sort == %w[admin owner]
        ["se requiere ser admin o owner", "admin_required"]
      else
        ["no tienes permiso para realizar esta acción", "forbidden"]
      end

    render_error(message || default_message, status: :forbidden, code: code || default_code)
    false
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

  def handle_invalid_json
    render_error("JSON inválido en el cuerpo de la petición", status: :bad_request, code: "invalid_json")
  end

  def handle_parameter_missing(exception)
    render_error(exception.message, status: :unprocessable_entity, code: "parameter_missing")
  end

  def handle_record_not_found
    render_error("recurso no encontrado", status: :not_found, code: "not_found")
  end

  def with_audit_context
    AuditLog.set_context(actor: current_user, organization: Current.organization)
    yield
  ensure
    AuditLog.reset_context!
  end
end
