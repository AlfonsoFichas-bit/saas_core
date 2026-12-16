# frozen_string_literal: true

module Organizations
  class MembershipsController < ApplicationController
    include Paginatable

    before_action :set_organization
    before_action :ensure_membership_in_org
    before_action :set_membership, only: [:update, :destroy]
    before_action :ensure_can_manage, only: [:update, :destroy]

    def index
      memberships, _meta = paginate(@organization.memberships.active.includes(:user).order(:created_at, :id))
      render json: memberships.map { |m| membership_summary(m) }
    end

    def update
      if params[:role].present?
        unless Membership::ROLES.include?(params[:role])
          render_error("rol inválido", status: :unprocessable_entity, code: "invalid_role")
          return
        end

        unless @current_membership.can_assign_role?(params[:role])
          render_error("no tienes permiso para asignar este rol", status: :forbidden, code: "role_assignment_forbidden")
          return
        end

        if @membership.owner? && params[:role] != "owner" && !@organization.has_multiple_owners?
          render_error("no se puede degradar al único owner", status: :forbidden, code: "last_owner_required")
          return
        end
      end

      if params[:state].present? && !Membership::STATES.include?(params[:state])
        render_error("estado inválido", status: :unprocessable_entity, code: "invalid_state")
        return
      end

      if params[:state] == "active" && !@membership.active? && !@organization.within_limit?(:max_members, @organization.occupied_seats_count)
        render_error("se alcanzó el límite de miembros del plan actual", status: :forbidden, code: "plan_limit_exceeded")
        return
      end

      if @membership.update(membership_params)
        render json: membership_summary(@membership)
      else
        render_validation_errors(@membership)
      end
    end

    def destroy
      if @membership.owner? && !@organization.has_multiple_owners?
        render_error("no se puede expulsar al único owner", status: :forbidden, code: "last_owner_required")
        return
      end

      @membership.update!(state: "suspended")
      head :no_content
    end

    def leave
      unless @current_membership
        render_error("no eres miembro de esta organización", status: :not_found, code: "membership_not_found")
        return
      end

      if @current_membership.owner? && !@organization.has_multiple_owners?
        render_error("no puedes salir siendo el único owner. Transfiere la propiedad primero", status: :forbidden, code: "last_owner_required")
        return
      end

      @current_membership.update!(state: "suspended")
      head :no_content
    end

    def transfer_ownership
      return unless authorize!("memberships:transfer_ownership", message: "no eres el owner actual", code: "owner_required")

      new_owner_membership = @organization.memberships.active.find_by(user_id: params[:new_owner_id], role: "admin")
      unless new_owner_membership
        render_error("el nuevo owner debe ser un admin activo de la organización", status: :unprocessable_entity, code: "invalid_new_owner")
        return
      end

      ActiveRecord::Base.transaction do
        @current_membership.update!(role: "admin")
        new_owner_membership.update!(role: "owner")
      end

      AuditLog.log!(
        action: "transfer_ownership",
        actor: current_user,
        organization: @organization,
        metadata: {
          resource_type: "Organization",
          resource_id: @organization.id,
          from_user_id: @current_membership.user_id,
          to_user_id: new_owner_membership.user_id
        }
      )

      render json: { message: "propiedad transferida" }
    end

    private

    def set_organization
      org_id = params[:organization_id] || params[:id]
      @organization = Organization.active.find_by(id: org_id)
      return if @organization

      render_error("organización no encontrada", status: :not_found, code: "organization_not_found")
    end

    def ensure_membership_in_org
      @current_membership = current_user.memberships.active.find_by(organization: @organization)
      return if @current_membership

      render_error("no perteneces a esta organización", status: :forbidden, code: "organization_forbidden")
    end

    def set_membership
      @membership = @organization.memberships.find_by(id: params[:id])
      return if @membership

      render_error("membresía no encontrada", status: :not_found, code: "membership_not_found")
    end

    def ensure_can_manage
      return if @current_membership&.can?("memberships:manage") && @current_membership.can_manage?(@membership)

      render_error("no puedes gestionar esta membresía", status: :forbidden, code: "membership_management_forbidden")
    end

    def membership_params
      params.permit(:role, :state)
    end

    def membership_summary(membership)
      {
        id: membership.id,
        user_id: membership.user_id,
        email: membership.user.email,
        role: membership.role,
        state: membership.state,
        created_at: membership.created_at
      }
    end
  end
end
