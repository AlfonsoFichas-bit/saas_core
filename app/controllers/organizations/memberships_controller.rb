# frozen_string_literal: true

module Organizations
  class MembershipsController < ApplicationController
    before_action :set_organization
    before_action :ensure_membership_in_org
    before_action :set_membership, only: [:update, :destroy]
    before_action :ensure_can_manage, only: [:update, :destroy]

    def index
      memberships = @organization.memberships.active.includes(:user)
      render json: memberships.map { |m| membership_summary(m) }
    end

    def update
      if params[:role].present?
        unless Membership::ROLES.include?(params[:role])
          render json: { error: "rol inválido" }, status: :unprocessable_entity
          return
        end

        unless @current_membership.can_assign_role?(params[:role])
          render json: { error: "no tienes permiso para asignar este rol" }, status: :forbidden
          return
        end

        if @membership.owner? && params[:role] != "owner" && !@organization.has_multiple_owners?
          render json: { error: "no se puede degradar al único owner" }, status: :forbidden
          return
        end
      end

      if params[:state].present? && !Membership::STATES.include?(params[:state])
        render json: { error: "estado inválido" }, status: :unprocessable_entity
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
        render json: { error: "no se puede expulsar al único owner" }, status: :forbidden
        return
      end

      @membership.update!(state: "suspended")
      head :no_content
    end

    def leave
      unless @current_membership
        render json: { error: "no eres miembro de esta organización" }, status: :not_found
        return
      end

      if @current_membership.owner? && !@organization.has_multiple_owners?
        render json: { error: "no puedes salir siendo el único owner. Transfiere la propiedad primero" }, status: :forbidden
        return
      end

      @current_membership.update!(state: "suspended")
      head :no_content
    end

    def transfer_ownership
      unless @current_membership.owner?
        render json: { error: "no eres el owner actual" }, status: :forbidden
        return
      end

      new_owner_membership = @organization.memberships.active.find_by(user_id: params[:new_owner_id], role: "admin")
      unless new_owner_membership
        render json: { error: "el nuevo owner debe ser un admin activo de la organización" }, status: :unprocessable_entity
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

      render json: { error: "organización no encontrada" }, status: :not_found
    end

    def ensure_membership_in_org
      @current_membership = current_user.memberships.active.find_by(organization: @organization)
      return if @current_membership

      render json: { error: "no perteneces a esta organización" }, status: :forbidden
    end

    def set_membership
      @membership = @organization.memberships.find_by(id: params[:id])
      return if @membership

      render json: { error: "membresía no encontrada" }, status: :not_found
    end

    def ensure_can_manage
      return if @current_membership&.can_manage?(@membership)

      render json: { error: "no puedes gestionar esta membresía" }, status: :forbidden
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
