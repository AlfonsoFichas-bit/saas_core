# frozen_string_literal: true

require "test_helper"

class PermissionsTest < ActiveSupport::TestCase
  test "owner tiene todos los permisos definidos" do
    assert_equal Permissions::ALL, Permissions.for_role("owner")
    assert Permissions.allowed?("owner", "organizations:delete")
    assert Permissions.allowed?("owner", "memberships:transfer_ownership")
    assert Permissions.allowed?("owner", "audit_logs:read")
  end

  test "admin tiene gestión y auditoría pero no puede eliminar organización ni transferir ownership" do
    assert Permissions.allowed?("admin", "organizations:update")
    assert Permissions.allowed?("admin", "projects:create")
    assert Permissions.allowed?("admin", "settings:write")
    assert Permissions.allowed?("admin", "settings:read_secrets")
    assert Permissions.allowed?("admin", "audit_logs:read")

    assert_not Permissions.allowed?("admin", "organizations:delete")
    assert_not Permissions.allowed?("admin", "memberships:transfer_ownership")
  end

  test "member y viewer solo tienen permisos de lectura básica" do
    %w[member viewer].each do |role|
      assert Permissions.allowed?(role, "organizations:read")
      assert Permissions.allowed?(role, "projects:read")
      assert Permissions.allowed?(role, "settings:read")

      assert_not Permissions.allowed?(role, "projects:create")
      assert_not Permissions.allowed?(role, "settings:write")
      assert_not Permissions.allowed?(role, "settings:read_secrets")
      assert_not Permissions.allowed?(role, "audit_logs:read")
      assert_not Permissions.allowed?(role, "invitations:create")
    end
  end

  test "niega por defecto roles desconocidos o permisos inexistentes" do
    assert_equal [], Permissions.for_role("superadmin")
    assert_equal [], Permissions.for_role(nil)
    assert_not Permissions.allowed?("owner", "permiso:inexistente")
    assert_not Permissions.allowed?("desconocido", "projects:read")
  end

  test "roles_for devuelve los roles que poseen un permiso" do
    assert_equal ["owner"], Permissions.roles_for("organizations:delete")
    assert_equal %w[owner admin], Permissions.roles_for("audit_logs:read")
    assert_equal [], Permissions.roles_for("permiso:inexistente")
  end
end
