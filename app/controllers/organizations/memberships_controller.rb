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
    if params[:role] && !Membership::ROLES.include?(params[:role])
      render json: { error: "rol inválido" }, status: :unprocessable_entity
      return
    end

    if params[:role] && @membership.role == "owner" && params[:role] != "owner"
      unless @organization.has_multiple_owners?
        render json: { error: "no se puede degradar al único owner" }, status: :forbidden
        return
      end
    end

    if @membership.update(membership_params)
      render json: membership_summary(@membership)
    else
      render json: { errors: @membership.errors.full_messages }, status: :unprocessable_entity
    end
  end

  def destroy
    if @membership.role == "owner" && !@organization.has_multiple_owners?
      render json: { error: "no se puede expulsar al único owner" }, status: :forbidden
      return
    end

    @membership.update!(state: "suspended")
    head :no_content
  end

  def leave
    membership = current_user.memberships.active.find_by(organization: @organization)
    render json: { error: "no eres miembro de esta organización" }, status: :not_found unless membership

    if membership.role == "owner" && !@organization.has_multiple_owners?
      render json: { error: "no puedes salir siendo el único owner. Transfiere la propiedad primero" }, status: :forbidden
      return
    end

    membership.update!(state: "suspended")
    session.delete(:organization_id) if session[:organization_id] == @organization.id
    head :no_content
  end

  def transfer_ownership
    new_owner_id = params[:new_owner_id]
    new_owner_membership = @organization.memberships.active.find_by(user_id: new_owner_id, role: "admin")

    render json: { error: "el nuevo owner debe ser un admin activo de la organización" }, status: :unprocessable_entity unless new_owner_membership
    return unless new_owner_membership

    current_owner = current_user.memberships.active.find_by(organization: @organization, role: "owner")
    render json: { error: "no eres el owner actual" }, status: :forbidden unless current_owner
    return unless current_owner

    ActiveRecord::Base.transaction do
      current_owner.update!(role: "admin")
      new_owner_membership.update!(role: "owner")
    end

    AuditLog.log!(
      action: "transfer_ownership",
      actor: current_user,
      organization: @organization,
      metadata: {
        resource_type: "Organization",
        resource_id: @organization.id,
        from_user_id: current_owner.user_id,
        to_user_id: new_owner_membership.user_id
      }
    )

    render json: { message: "propiedad transferida" }
  end

  private

  def set_organization
    org_id = params[:organization_id] || params[:id]
    @organization = Organization.active.find_by(id: org_id)
    render json: { error: "organización no encontrada" }, status: :not_found unless @organization
  end

  def ensure_membership_in_org
    membership = current_user.memberships.active.find_by(organization: @organization)
    render json: { error: "no perteneces a esta organización" }, status: :forbidden unless membership
  end

  def set_membership
    @membership = @organization.memberships.find_by(id: params[:id])
    render json: { error: "membresía no encontrada" }, status: :not_found unless @membership
  end

  def ensure_can_manage
    current_membership = current_user.memberships.active.find_by(organization: @organization)
    unless current_membership&.can_manage?(@membership)
      render json: { error: "no puedes gestionar esta membresía" }, status: :forbidden
    end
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
