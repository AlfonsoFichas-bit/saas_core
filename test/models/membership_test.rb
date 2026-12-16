require "test_helper"

class MembershipTest < ActiveSupport::TestCase
  test "debe guardar membresía con rol y estado válidos" do
    membership = build(:membership)
    assert membership.save
  end

  test "rol debe ser uno de los permitidos" do
    membership = build(:membership, role: "superadmin")
    assert_not membership.save
    assert_includes membership.errors[:role], "is not included in the list"
  end

  test "estado debe ser activo o suspendido" do
    membership = build(:membership, state: "eliminado")
    assert_not membership.save
    assert_includes membership.errors[:state], "is not included in the list"
  end

  test "no permite dos membresías activas del mismo usuario en la misma organización" do
    user = create(:user)
    org = create(:organization)
    create(:membership, user: user, organization: org, state: "active")

    assert_raises ActiveRecord::RecordNotUnique do
      create(:membership, user: user, organization: org, state: "active")
    end
  end

  test "owner? devuelve true para rol owner" do
    membership = build(:membership, role: "owner")
    assert membership.owner?
  end

  test "owner? devuelve false para rol member" do
    membership = build(:membership, role: "member")
    assert_not membership.owner?
  end

  test "admin? devuelve true para owner y admin" do
    assert build(:membership, role: "owner").admin?
    assert build(:membership, role: "admin").admin?
    assert_not build(:membership, role: "member").admin?
  end

  test "can_manage? permite a owner gestionar member" do
    org = create(:organization)
    owner_membership = create(:membership, organization: org, role: "owner", state: "active")
    member_membership = create(:membership, organization: org, role: "member", state: "active")

    assert owner_membership.can_manage?(member_membership)
  end

  test "can_manage? no permite a un miembro gestionarse a sí mismo" do
    membership = create(:membership, role: "owner", state: "active")
    assert_not membership.can_manage?(membership)
  end

  test "can_manage? permite a owner único gestionar admin y viewer" do
    org = create(:organization)
    owner = create(:membership, organization: org, role: "owner", state: "active")
    admin = create(:membership, organization: org, role: "admin", state: "active")
    viewer = create(:membership, organization: org, role: "viewer", state: "active")

    assert owner.can_manage?(admin)
    assert owner.can_manage?(viewer)
    assert admin.can_manage?(viewer)
    assert_not admin.can_manage?(owner)
  end

  test "can_assign_role? impide que admin asigne owner o admin" do
    owner = build(:membership, role: "owner")
    admin = build(:membership, role: "admin")

    assert owner.can_assign_role?("owner")
    assert admin.can_assign_role?("member")
    assert admin.can_assign_role?("viewer")
    assert_not admin.can_assign_role?("admin")
    assert_not admin.can_assign_role?("owner")
  end

  test "can? y permissions delegan en RBAC centralizado y niegan membresías suspendidas" do
    org = create(:organization)
    owner = create(:membership, organization: org, role: "owner", state: "active")
    admin = create(:membership, organization: org, role: "admin", state: "active")
    suspended_owner = create(:membership, organization: org, role: "owner", state: "suspended")
    member = create(:membership, organization: org, role: "member", state: "active")

    assert owner.can?("organizations:delete")
    assert admin.can?("audit_logs:read")
    assert_not admin.can?("organizations:delete")
    assert_includes admin.permissions, "projects:create"

    assert_equal [], suspended_owner.permissions
    assert_not suspended_owner.can?("organizations:read")
    assert_not suspended_owner.can_manage?(member)
  end
end
