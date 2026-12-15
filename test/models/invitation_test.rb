require "test_helper"

class InvitationTest < ActiveSupport::TestCase
  test "debe guardar invitación con email, rol y organización válidos" do
    invitation = build(:invitation)
    assert invitation.save
  end

  test "no debe guardar invitación sin email" do
    invitation = build(:invitation, email: nil)
    assert_not invitation.save
    assert_includes invitation.errors.full_messages, "Email can't be blank"
  end

  test "token se genera automáticamente antes de validar" do
    invitation = build(:invitation, token: nil)
    invitation.valid?
    assert_not_nil invitation.token
  end

  test "token debe ser único" do
    create(:invitation, token: "token-duplicado")
    invitation = build(:invitation, token: "token-duplicado")
    assert_not invitation.save
    assert_includes invitation.errors.full_messages, "Token has already been taken"
  end

  test "expires_at no puede ser en el pasado" do
    invitation = build(:invitation, expires_at: 1.hour.ago)
    assert_not invitation.valid?
    assert_includes invitation.errors.full_messages, "Expires at debe ser una fecha futura"
  end

  test "accepted? devuelve true si accepted_at está presente" do
    invitation = build(:invitation, accepted_at: nil)
    assert_not invitation.accepted?

    invitation.accepted_at = Time.current
    assert invitation.accepted?
  end

  test "expired? devuelve true si expires_at pasó" do
    invitation = build(:invitation, expires_at: 1.hour.ago)
    assert invitation.expired?

    invitation.expires_at = 72.hours.from_now
    assert_not invitation.expired?
  end

  test "scope pending devuelve solo invitaciones no aceptadas y no expiradas" do
    org = create(:organization)
    create(:invitation, organization: org, accepted_at: nil, expires_at: 72.hours.from_now)
    create(:invitation, organization: org, accepted_at: Time.current, expires_at: 72.hours.from_now)
    expired = create(:invitation, organization: org, accepted_at: nil)
    expired.update_columns(expires_at: 1.hour.ago)

    assert_equal 1, Invitation.pending.count
  end
end
