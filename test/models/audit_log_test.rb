require "test_helper"

class AuditLogTest < ActiveSupport::TestCase
  test "debe guardar auditoría con actor, organización y acción válidos" do
    user = create(:user)
    org = create(:organization)
    create(:membership, user: user, organization: org, role: "owner")

    assert_difference "AuditLog.count", 1 do
      AuditLog.log!(
        action: "create",
        metadata: { resource_type: "Organization", resource_id: 1 },
        actor: user,
        organization: org
      )
    end
  end

  test "debe guardar auditoría sin actor (opcional)" do
    org = create(:organization)

    assert_difference "AuditLog.count", 1 do
      AuditLog.log!(
        action: "create",
        metadata: { resource_type: "Organization", resource_id: 1 },
        organization: org
      )
    end
  end

  test "debe guardar auditoría sin organización (opcional)" do
    user = create(:user)

    assert_difference "AuditLog.count", 1 do
      AuditLog.log!(
        action: "create",
        metadata: { resource_type: "User", resource_id: 1 },
        actor: user
      )
    end
  end

  test "metadata se serializa como JSON" do
    user = create(:user)
    org = create(:organization)
    create(:membership, user: user, organization: org, role: "owner")

    log = AuditLog.create!(
      actor: user,
      organization: org,
      action: "test",
      metadata: { clave: "valor", numero: 42 }
    )

    assert_equal "valor", log.metadata["clave"]
    assert_equal 42, log.metadata["numero"]
  end

  test "scope por organización" do
    user = create(:user)
    org1 = create(:organization)
    org2 = create(:organization)
    create(:membership, user: user, organization: org1, role: "owner")
    create(:membership, user: user, organization: org2, role: "member")

    AuditLog.where(organization: [org1, org2]).delete_all

    AuditLog.log!(action: "create", metadata: {}, actor: user, organization: org1)
    AuditLog.log!(action: "create", metadata: {}, actor: user, organization: org2)

    assert_equal 1, AuditLog.where(organization: org1).count
    assert_equal 1, AuditLog.where(organization: org2).count
    assert_equal 2, AuditLog.count
  end
end
