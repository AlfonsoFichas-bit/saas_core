module Organizations
  class InvitationsController < ApplicationController
  before_action :set_organization, only: [:create, :index, :destroy]
  before_action :ensure_admin_or_owner, only: [:create, :destroy]
  before_action :set_invitation, only: [:destroy]
  before_action :set_invitation_by_token, only: [:accept]

  def create
    email = params[:email].to_s.downcase
    role = params[:role] || "member"

    unless Membership::ROLES.include?(role)
      render json: { error: "rol inválido" }, status: :unprocessable_entity
      return
    end

    if Invitation.pending.where(organization: @organization, email: email).exists?
      render json: { error: "ya existe una invitación pendiente para este email" }, status: :unprocessable_entity
      return
    end

    if User.find_by(email: email)&.memberships&.active&.where(organization: @organization)&.exists?
      render json: { error: "el usuario ya es miembro de esta organización" }, status: :unprocessable_entity
      return
    end

    invitation = @organization.invitations.create!(
      email: email,
      role: role,
      invited_by: current_user,
      expires_at: 72.hours.from_now
    )

    render json: { id: invitation.id, email: invitation.email, role: invitation.role, expires_at: invitation.expires_at }, status: :created
  rescue ActiveRecord::RecordInvalid => e
    render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
  end

  def index
    invitations = @organization.invitations.pending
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

    unless current_user
      render json: { error: "inicia sesión o regístrate para aceptar esta invitación" }, status: :unauthorized
      return
    end

    if current_user.memberships.active.where(organization: @invitation.organization).exists?
      render json: { error: "ya eres miembro de esta organización" }, status: :unprocessable_entity
      return
    end

    ActiveRecord::Base.transaction do
      @invitation.update!(accepted_at: Time.current)
      @invitation.organization.memberships.create!(
        user: current_user,
        role: @invitation.role,
        state: "active"
      )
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

    render json: { message: "invitación aceptada", organization_id: @invitation.organization_id, role: @invitation.role }
  end

  private

  def set_organization
    org_id = params[:organization_id] || params[:id]
    @organization = Organization.active.find_by(id: org_id)
    render json: { error: "organización no encontrada" }, status: :not_found unless @organization
  end

  def ensure_admin_or_owner
    membership = current_user.memberships.active.find_by(organization: @organization, role: %w[owner admin])
    render json: { error: "se requiere ser admin o owner" }, status: :forbidden unless membership
  end

  def set_invitation
    @invitation = @organization.invitations.find_by(id: params[:id])
    render json: { error: "invitación no encontrada" }, status: :not_found unless @invitation
  end

  def set_invitation_by_token
    @invitation = Invitation.find_by(token: params[:token])
    render json: { error: "invitación no encontrada" }, status: :not_found unless @invitation
  end

  def invitation_summary(invitation)
    {
      id: invitation.id,
      email: invitation.email,
      role: invitation.role,
      expires_at: invitation.expires_at,
      invited_by: invitation.invited_by.email
    }
  end
end
end
