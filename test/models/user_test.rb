require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "debe guardar usuario con email y password válidos" do
    user = build(:user)
    assert user.save
  end

  test "no debe guardar usuario sin email" do
    user = build(:user, email: nil)
    assert_not user.save
    assert_includes user.errors.full_messages, "Email can't be blank"
  end

  test "no debe guardar usuario con email duplicado" do
    create(:user, email: "duplicado@ejemplo.com")
    user = build(:user, email: "duplicado@ejemplo.com")
    assert_not user.save
    assert_includes user.errors.full_messages, "Email has already been taken"
  end

  test "autentica con password correcto" do
    user = create(:user, password: "TestPassword123!")
    assert user.authenticate("TestPassword123!")
  end

  test "no autentica con password incorrecto" do
    user = create(:user, password: "TestPassword123!")
    assert_not user.authenticate("mal123")
  end

  test "active_memberships devuelve solo membresías activas" do
    user = create(:user)
    org = create(:organization)
    create(:membership, user: user, organization: org, state: "active")
    create(:membership, user: user, organization: create(:organization), state: "suspended")

    assert_equal 1, user.active_memberships.count
  end

  test "membership_for devuelve la membresía de una organización específica" do
    user = create(:user)
    org = create(:organization)
    membership = create(:membership, user: user, organization: org)

    assert_equal membership, user.membership_for(org)
  end
end
