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
end
