# frozen_string_literal: true

class Auth::MeController < ApplicationController
  def show
    organizations_count = current_user.active_organizations.count
    active_org_payload = build_active_organization_payload

    render json: {
      user: {
        id: current_user.id,
        email: current_user.email,
        email_verified: current_user.email_verified,
        created_at: current_user.created_at
      },
      active_organization: active_org_payload,
      organizations_count: organizations_count,
      organization_selection_required: active_org_payload.nil? && organizations_count > 1
    }
  end

  private

  def build_active_organization_payload
    organization = Current.organization
    return nil if organization.nil?

    membership = current_user.memberships.active.find_by(organization: organization)
    return nil if membership.nil?

    {
      id: organization.id,
      name: organization.name,
      slug: organization.slug,
      timezone: organization.timezone,
      plan: organization.plan,
      plan_limits: organization.plan_limits,
      role: membership.role,
      permissions: membership.permissions
    }
  end
end
