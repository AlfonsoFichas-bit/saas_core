# frozen_string_literal: true

module Organizations
  class InvitationsController < ApplicationController
    include Paginatable

    before_action :set_organization, only: [:create, :index, :destroy]
    before_action :ensure_admin_or_owner, only: [:index, :create, :destroy]
    before_action :set_invitation, only: [:destroy]
    before_action :set_invitation_by_token, only: [:accept]

    def create
      email = params[:email].to_s.strip.downcase
      role = params[:role].presence || "member"

      unless Membership::ROLES.include?(role)
        render_error("rol inválido", status: :unprocessable_entity, code: "invalid_role")
        return
      end

      unless @current_membership.can_assign_role?(role)
        render_error("no tienes permiso para invitar con este rol", status: :forbidden, code: "role_assignment_forbidden")
        return
      end

      if Invitation.pending.exists?(organization: @organization, email: email)
        render_error("ya existe una invitación pendiente para este email", status: :unprocessable_entity, code: "invitation_already_pending")
        return
      end

      if User.find_by(email: email)&.memberships&.active&.exists?(organization: @organization)
        render_error("el usuario ya es miembro de esta organización", status: :unprocessable_entity, code: "already_member")
        return
      end

      unless @organization.within_limit?(:max_members, @organization.occupied_seats_count)
        render_error("se alcanzó el límite de miembros del plan actual", status: :forbidden, code: "plan_limit_exceeded")
        return
      end

      invitation = @organization.invitations.create!(
        email: email,
        role: role,
        invited_by: current_user,
        expires_at: 72.hours.from_now
      )

      InvitationMailer.invite(invitation: invitation, raw_token: invitation.raw_token).deliver_later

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
      invitations, _meta = paginate(@organization.invitations.pending.includes(:invited_by).order(created_at: :desc, id: :desc))
      render json: invitations.map { |i| invitation_summary(i) }
    end

    def destroy
      @invitation.destroy!
      head :no_content
    end

    def accept
      if @invitation.accepted?
        render_error("invitación ya aceptada", status: :unprocessable_entity, code: "invitation_already_accepted")
        return
      end

      if @invitation.expired?
        render_error("invitación expirada", status: :unprocessable_entity, code: "invitation_expired")
        return
      end

      unless @invitation.organization.active?
        render_error("la organización ya no está activa", status: :unprocessable_entity, code: "organization_inactive")
        return
      end

      unless current_user.email.casecmp?(@invitation.email)
        render_error("esta invitación pertenece a otro correo electrónico", status: :forbidden, code: "invitation_email_mismatch")
        return
      end

      existing_membership = current_user.memberships.find_by(organization: @invitation.organization)
      if existing_membership&.state == "active"
        render_error("ya eres miembro de esta organización", status: :unprocessable_entity, code: "already_member")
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

      render_error("organización no encontrada", status: :not_found, code: "organization_not_found")
    end

    def ensure_admin_or_owner
      @current_membership = current_user.memberships.active.find_by(organization: @organization)
      permission = case action_name
      when "index" then "invitations:read"
      when "create" then "invitations:create"
      when "destroy" then "invitations:revoke"
      else "invitations:read"
      end

      authorize!(permission)
    end

    def set_invitation
      @invitation = @organization.invitations.find_by(id: params[:id])
      return if @invitation

      render_error("invitación no encontrada", status: :not_found, code: "invitation_not_found")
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
