# frozen_string_literal: true

class OrganizationsController < ApplicationController
  before_action :set_organization, only: [:show, :update, :destroy]
  before_action :ensure_membership, only: [:show, :update, :destroy]
  before_action :ensure_owner_or_admin, only: [:update]
  before_action :ensure_owner, only: [:destroy]

  def index
    organizations = current_user.active_organizations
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
    render_validation_errors(e.record)
  end

  def update
    if @organization.update(organization_params)
      render json: organization_detail(@organization)
    else
      render_validation_errors(@organization)
    end
  end

  def destroy
    @organization.soft_delete!
    head :no_content
  end

  def switch
    organization = Organization.active.find_by(id: params[:id])
    membership = current_user.memberships.active.find_by(organization: organization) if organization

    unless membership
      render_error("no perteneces a esa organización", status: :forbidden, code: "organization_forbidden")
      return
    end

    access_token = JwtAuthenticatable.encode_access_token(
      user: current_user,
      organization_id: organization.id
    )

    render json: {
      organization_id: organization.id,
      slug: organization.slug,
      access_token: access_token,
      expires_in: RodauthConfig::JWT_ACCESS_TOKEN_TTL.to_i
    }
  end

  private

  def set_organization
    @organization = Organization.active.find_by(id: params[:id])
    return if @organization

    render_error("organización no encontrada", status: :not_found, code: "organization_not_found")
  end

  def ensure_membership
    @current_membership = current_user.memberships.active.find_by(organization: @organization)
    return if @current_membership

    render_error("no perteneces a esta organización", status: :forbidden, code: "organization_forbidden")
  end

  def ensure_owner_or_admin
    return if @current_membership&.admin?

    render_error("se requiere ser admin o owner", status: :forbidden, code: "admin_required")
  end

  def ensure_owner
    return if @current_membership&.owner?

    render_error("se requiere ser owner", status: :forbidden, code: "owner_required")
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
