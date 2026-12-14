class OrganizationsController < ApplicationController
  before_action :set_organization, only: [:show, :update, :destroy]
  before_action :ensure_membership, only: [:show, :update, :destroy]
  before_action :ensure_owner, only: [:destroy]

  def index
    organizations = current_user.organizations.active
    render json: organizations.map { |org| organization_summary(org) }
  end

  def show
    render json: organization_detail(@organization)
  end

  def create
    organization = Organization.new(organization_params)
    ActiveRecord::Base.transaction do
      organization.save!
      organization.memberships.create!(user: current_user, role: "owner", state: "active")
    end
    render json: organization_detail(organization), status: :created
  rescue ActiveRecord::RecordInvalid => e
    render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
  end

  def update
    if @organization.update(organization_params)
      render json: organization_detail(@organization)
    else
      render json: { errors: @organization.errors.full_messages }, status: :unprocessable_entity
    end
  end

  def destroy
    membership = current_user.memberships.active.find_by(organization: @organization, role: "owner")
    render json: { error: "se requiere ser owner" }, status: :forbidden unless membership

    @organization.soft_delete!
    head :no_content
  end

  def switch
    organization = Organization.active.find_by(id: params[:id])
    membership = current_user.memberships.active.find_by(organization: organization) if organization

    if membership
      session[:organization_id] = organization.id
      render json: { organization_id: organization.id, slug: organization.slug }
    else
      render json: { error: "no perteneces a esa organización" }, status: :forbidden
    end
  end

  private

  def set_organization
    @organization = Organization.active.find_by(id: params[:id])
    render json: { error: "organización no encontrada" }, status: :not_found unless @organization
  end

  def ensure_membership
    membership = current_user.memberships.active.find_by(organization: @organization)
    render json: { error: "no perteneces a esta organización" }, status: :forbidden unless membership
  end

  def ensure_owner
    membership = current_user.memberships.active.find_by(organization: @organization, role: "owner")
    render json: { error: "se requiere ser owner" }, status: :forbidden unless membership
  end

  def organization_params
    params.permit(:name, :slug, :timezone)
  end

  def organization_summary(org)
    {
      id: org.id,
      name: org.name,
      slug: org.slug,
      timezone: org.timezone,
      role: current_user.membership_for(org)&.role
    }
  end

  def organization_detail(org)
    {
      id: org.id,
      name: org.name,
      slug: org.slug,
      timezone: org.timezone,
      members_count: org.memberships.active.count,
      role: current_user.membership_for(org)&.role
    }
  end
end
