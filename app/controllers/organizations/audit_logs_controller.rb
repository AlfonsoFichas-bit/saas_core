# frozen_string_literal: true

require "time"

module Organizations
  class AuditLogsController < ApplicationController
    include Paginatable

    before_action :set_organization
    before_action :ensure_membership
    before_action :authorize_read

    def index
      scope = @organization.audit_logs.includes(:actor).order(created_at: :desc, id: :desc)
      scope = apply_filters(scope)
      return if performed?

      logs, meta = paginate(scope)

      render json: {
        data: logs.map { |log| audit_log_summary(log) },
        meta: meta
      }
    end

    private

    def set_organization
      @organization = Organization.active.find_by(id: params[:organization_id])
      return if @organization

      render_error("organización no encontrada", status: :not_found, code: "organization_not_found")
    end

    def ensure_membership
      @current_membership = current_user.memberships.active.find_by(organization: @organization)
      return if @current_membership

      render_error("no perteneces a esta organización", status: :forbidden, code: "organization_forbidden")
    end

    def authorize_read
      authorize!("audit_logs:read")
    end

    def apply_filters(scope)
      event_filter = params[:event].presence || request.query_parameters["action"].presence
      scope = scope.where(action: event_filter) if event_filter.present?

      if params[:actor_id].present?
        unless params[:actor_id].to_s.match?(/\A\d+\z/)
          render_error("actor_id debe ser un entero positivo", status: :unprocessable_entity, code: "invalid_filter")
          return scope
        end

        scope = scope.where(actor_id: params[:actor_id].to_i)
      end

      if params[:from].present?
        from_time = parse_iso8601_param(:from)
        return scope if performed?

        scope = scope.where("created_at >= ?", from_time)
      end

      if params[:to].present?
        to_time = parse_iso8601_param(:to)
        return scope if performed?

        scope = scope.where("created_at <= ?", to_time)
      end

      scope
    end

    def parse_iso8601_param(param_name)
      Time.iso8601(params[param_name].to_s)
    rescue ArgumentError
      render_error("#{param_name} debe tener formato ISO-8601 válido", status: :unprocessable_entity, code: "invalid_date_format")
      nil
    end

    def audit_log_summary(log)
      {
        id: log.id,
        action: log.action,
        actor_id: log.actor_id,
        actor_email: log.actor&.email,
        organization_id: log.organization_id,
        metadata: log.metadata,
        created_at: log.created_at
      }
    end
  end
end
