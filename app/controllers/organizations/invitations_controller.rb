# frozen_string_literal: true

module Organizations
  class InvitationsController < ApplicationController
    before_action :set_organization, only: [:create, :index, :destroy]
    before_action :ensure_admin_or_owner, only: [:index, :create, :destroy]
    before_action :set_invitation, only: [:destroy]
    before_action :set_invitation_by_token, only: [:accept]

    def create
      email = params[:email].to_s.strip.downcase
      role = params[:role].presence || "member"

      unless Membership::ROLES.include?(role)
        render json: { error: "rol inválido" }, status: :unprocessable_entity
        return
      end

      unless @current_membership.can_assign_role?(role)
        render json: { error: "no tienes permiso para invitar con este rol" }, status: :forbidden
        return
      end

      if Invitation.pending.exists?(organization: @organization, email: email)
        render json: { error: "ya existe una invitación pendiente para este email" }, status: :unprocessable_entity
        return
      end

      if User.find_by(email: email)&.memberships&.active&.exists?(organization: @organization)
        render json: { error: "el usuario ya es miembro de esta organización" }, status: :unprocessable_entity
        return
      end

      invitation = @organization.invitations.create!(
        email: email,
        role: role,
        invited_by: current_user,
        expires_at: 72.hours.from_now
      )

      render json: {
        id: invitation.id,
        email: invitation.email,
        role: invitation.role,
        expires_at: invitation.expires_at
      }, status: :created
    rescue ActiveRecord::RecordInvalid => e
      render_validation_errors(e.record)
    end

    def index
      invitations = @organization.invitations.pending.includes(:invited_by)
      render json: invitations.map { |i| invitation_summary(i) }
    end

    def destroy
      @invitation.destroy!
      head :no_content
    end

    def accept
      if @invitation.accepted?
        render json: { error: "invitación ya aceptada" }, status: :unprocessable_entity
        return
      end

      if @invitation.expired?
        render json: { error: "invitación expirada" }, status: :unprocessable_entity
        return
      end

      unless @invitation.organization.active?
        render json: { error: "la organización ya no está activa" }, status: :unprocessable_entity
        return
      end

      unless current_user.email.casecmp?(@invitation.email)
        render json: { error: "esta invitación pertenece a otro correo electrónico" }, status: :forbidden
        return
      end

      existing_membership = current_user.memberships.find_by(organization: @invitation.organization)
      if existing_membership&.state == "active"
        render json: { error: "ya eres miembro de esta organización" }, status: :unprocessable_entity
        return
      end

      ActiveRecord::Base.transaction do
        @invitation.update!(accepted_at: Time.current)
        if existing_membership
          existing_membership.update!(role: @invitation.role, state: "active")
        else
          @invitation.organization.memberships.create!(
            user: current_user,
            role: @invitation.role,
            state: "active"
          )
        end
      end

      AuditLog.log!(
        action: "aceptar_invitacion",
        actor: current_user,
        organization: @invitation.organization,
        metadata: {
          resource_type: "Invitation",
          resource_id: @invitation.id,
          email: @invitation.email,
          role: @invitation.role,
          organization_id: @invitation.organization_id
        }
      )

      render json: {
        message: "invitación aceptada",
        organization_id: @invitation.organization_id,
        role: @invitation.role
      }
    end

    private

    def set_organization
      org_id = params[:organization_id] || params[:id]
      @organization = Organization.active.find_by(id: org_id)
      return if @organization

      render json: { error: "organización no encontrada" }, status: :not_found
    end

    def ensure_admin_or_owner
      @current_membership = current_user.memberships.active.find_by(organization: @organization, role: %w[owner admin])
      return if @current_membership

      render json: { error: "se requiere ser admin o owner" }, status: :forbidden
    end

    def set_invitation
      @invitation = @organization.invitations.find_by(id: params[:id])
      return if @invitation

      render json: { error: "invitación no encontrada" }, status: :not_found
    end

    def set_invitation_by_token
      @invitation = Invitation.find_by_raw_token(params[:token])
      return if @invitation

      render_error("invitación no encontrada", status: :not_found, code: "invitation_not_found")
    end

    def invitation_summary(invitation)
      {
        id: invitation.id,
        email: invitation.email,
        role: invitation.role,
        expires_at: invitation.expires_at,
        invited_by: invitation.invited_by&.email
      }
    end
  end
end
