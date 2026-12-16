require "test_helper"

class OrganizationTest < ActiveSupport::TestCase
  test "debe guardar organización con nombre y slug válidos" do
    org = build(:organization)
    assert org.save
  end

  test "no debe guardar organización sin nombre" do
    org = build(:organization, name: nil)
    assert_not org.save
    assert_includes org.errors.full_messages, "Name can't be blank"
  end

  test "no debe guardar organización con slug duplicado" do
    create(:organization, slug: "mi-slug")
    org = build(:organization, slug: "mi-slug")
    assert_not org.save
    assert_includes org.errors.full_messages, "Slug has already been taken"
  end

  test "slug debe tener formato válido (minúsculas, números, guiones)" do
    org = build(:organization, slug: "Slug Invalido!")
    assert_not org.save
    assert_includes org.errors[:slug], "solo letras minúsculas, números y guiones"
  end

  test "soft_delete! marca deleted_at y active? devuelve false" do
    org = create(:organization)
    assert org.active?

    org.soft_delete!
    assert_not org.active?
    assert_not_nil org.deleted_at
  end

  test "scope active excluye organizaciones soft-deleted" do
    create(:organization, name: "Activa")
    create(:organization, name: "Inactiva").soft_delete!

    assert_equal 1, Organization.active.count
    assert_equal "Activa", Organization.active.first.name
  end

  test "owners devuelve solo membresías owner activas" do
    org = create(:organization)
    user1 = create(:user)
    user2 = create(:user)
    create(:membership, user: user1, organization: org, role: "owner", state: "active")
    create(:membership, user: user2, organization: org, role: "admin", state: "active")

    assert_equal 1, org.owners.count
    assert_equal user1, org.owners.first.user
  end

  test "has_multiple_owners? devuelve true si hay más de un owner" do
    org = create(:organization)
    create(:membership, user: create(:user), organization: org, role: "owner", state: "active")
    create(:membership, user: create(:user), organization: org, role: "owner", state: "active")

    assert org.has_multiple_owners?
  end

  test "has_multiple_owners? devuelve false con un solo owner" do
    org = create(:organization)
    create(:membership, user: create(:user), organization: org, role: "owner", state: "active")

    assert_not org.has_multiple_owners?
  end

  test "plan por defecto es free y rechaza planes inválidos" do
    org = create(:organization)
    assert_equal "free", org.plan

    org.plan = "platinum"
    assert_not org.valid?
    assert_includes org.errors[:plan], "is not included in the list"
  end

  test "plan_limits, limit_for y entitlement? reflejan capacidades de cada plan" do
    free_org = build(:organization, plan: "free")
    assert_equal 5, free_org.limit_for(:max_members)
    assert_equal 10, free_org.limit_for(:max_projects)
    assert_equal 30, free_org.limit_for(:audit_logs_retention_days)
    assert_not free_org.entitlement?(:webhooks_enabled)

    pro_org = build(:organization, plan: "pro")
    assert_equal 50, pro_org.limit_for(:max_members)
    assert_equal 100, pro_org.limit_for(:max_projects)
    assert_equal 365, pro_org.limit_for(:audit_logs_retention_days)
    assert pro_org.entitlement?(:webhooks_enabled)

    ent_org = build(:organization, plan: "enterprise")
    assert_nil ent_org.limit_for(:max_members)
    assert_nil ent_org.limit_for(:max_projects)
    assert_nil ent_org.limit_for(:audit_logs_retention_days)
    assert ent_org.entitlement?(:webhooks_enabled)
  end

  test "within_limit? valida cuotas finitas y permite ilimitado en enterprise" do
    free_org = build(:organization, plan: "free")
    assert free_org.within_limit?(:max_projects, 9)
    assert_not free_org.within_limit?(:max_projects, 10)
    assert_not free_org.within_limit?(:max_projects, 12)

    ent_org = build(:organization, plan: "enterprise")
    assert ent_org.within_limit?(:max_projects, 10_000)
    assert ent_org.within_limit?(:max_members, 10_000)
  end

  test "occupied_seats_count suma membresías activas e invitaciones pendientes únicamente" do
    org = create(:organization)
    owner = create(:user)
    create(:membership, user: owner, organization: org, role: "owner", state: "active")
    create(:membership, user: create(:user), organization: org, role: "member", state: "active")
    create(:membership, user: create(:user), organization: org, role: "member", state: "suspended")

    create(:invitation, organization: org, email: "pendiente@ejemplo.com", role: "member", invited_by: owner)
    create(:invitation, organization: org, email: "aceptada@ejemplo.com", role: "member", invited_by: owner, accepted_at: Time.current)
    expirada = create(:invitation, organization: org, email: "expirada@ejemplo.com", role: "member", invited_by: owner)
    expirada.update_columns(expires_at: 1.hour.ago)

    assert_equal 3, org.occupied_seats_count
  end
end
