# frozen_string_literal: true

module Permissions
  ALL = %w[
    organizations:read
    organizations:update
    organizations:delete
    memberships:read
    memberships:manage
    memberships:transfer_ownership
    invitations:read
    invitations:create
    invitations:revoke
    settings:read
    settings:read_secrets
    settings:write
    projects:read
    projects:create
    projects:update
    projects:delete
    audit_logs:read
  ].freeze

  ROLE_PERMISSIONS = {
    "owner" => ALL,
    "admin" => (ALL - %w[organizations:delete memberships:transfer_ownership]).freeze,
    "member" => %w[
      organizations:read
      memberships:read
      settings:read
      projects:read
    ].freeze,
    "viewer" => %w[
      organizations:read
      memberships:read
      settings:read
      projects:read
    ].freeze
  }.freeze

  def self.for_role(role)
    ROLE_PERMISSIONS.fetch(role.to_s, [])
  end

  def self.allowed?(role, permission)
    for_role(role).include?(permission.to_s)
  end

  def self.roles_for(permission)
    perm = permission.to_s
    ROLE_PERMISSIONS.each_with_object([]) do |(role, perms), allowed_roles|
      allowed_roles << role if perms.include?(perm)
    end
  end
end
