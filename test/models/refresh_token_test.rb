# frozen_string_literal: true

require "test_helper"

class RefreshTokenTest < ActiveSupport::TestCase
  test "create_for_user guarda digest SHA-256 sin texto plano y permite búsqueda por token" do
    user = create(:user)

    raw_token = RefreshToken.create_for_user(
      user: user,
      user_agent: "TestAgent/1.0",
      ip_address: "203.0.113.5"
    )

    stored = RefreshToken.find_by_token(raw_token)
    assert_not_nil stored
    assert_equal user.id, stored.user_id
    assert_not_equal raw_token, stored.token_digest
    assert_equal Digest::SHA256.hexdigest(raw_token), stored.token_digest
    assert_not_nil stored.jti
    assert_equal "TestAgent/1.0", stored.user_agent
    assert_equal "203.0.113.5", stored.ip_address
    assert stored.active?
    assert_not stored.revoked?
    assert_not stored.expired?
  end

  test "find_by_token devuelve nil para token inexistente" do
    assert_nil RefreshToken.find_by_token("token-inexistente")
  end

  test "revoke! marca revoked_at y desactiva el token" do
    user = create(:user)
    raw_token = RefreshToken.create_for_user(user: user)
    stored = RefreshToken.find_by_token(raw_token)

    stored.revoke!
    stored.reload

    assert stored.revoked?
    assert_not stored.active?
    assert_not_nil stored.revoked_at
  end

  test "expired? devuelve true cuando expires_at ya pasó" do
    user = create(:user)
    raw_token = RefreshToken.create_for_user(user: user)
    stored = RefreshToken.find_by_token(raw_token)
    stored.update!(expires_at: 1.minute.ago)

    assert stored.expired?
    assert_not stored.active?
  end

  test "scopes active, revoked y expired filtran correctamente" do
    user = create(:user)

    active_raw = RefreshToken.create_for_user(user: user)
    revoked_raw = RefreshToken.create_for_user(user: user)
    expired_raw = RefreshToken.create_for_user(user: user)

    active_token = RefreshToken.find_by_token(active_raw)
    revoked_token = RefreshToken.find_by_token(revoked_raw)
    expired_token = RefreshToken.find_by_token(expired_raw)

    revoked_token.revoke!
    expired_token.update!(expires_at: 1.hour.ago)

    assert_equal [active_token.id], user.refresh_tokens.active.pluck(:id)
    assert_equal [revoked_token.id], user.refresh_tokens.revoked.pluck(:id)
    assert_equal [expired_token.id], user.refresh_tokens.expired.pluck(:id)
  end

  test "valida unicidad de token_digest y jti" do
    user = create(:user)
    existing = RefreshToken.create!(
      user: user,
      token_digest: Digest::SHA256.hexdigest("dup-token"),
      jti: "dup-jti",
      expires_at: 1.day.from_now
    )

    duplicate_digest = RefreshToken.new(
      user: user,
      token_digest: existing.token_digest,
      jti: SecureRandom.uuid,
      expires_at: 1.day.from_now
    )
    assert_not duplicate_digest.valid?
    assert_includes duplicate_digest.errors[:token_digest], "has already been taken"

    duplicate_jti = RefreshToken.new(
      user: user,
      token_digest: Digest::SHA256.hexdigest("otro-token"),
      jti: existing.jti,
      expires_at: 1.day.from_now
    )
    assert_not duplicate_jti.valid?
    assert_includes duplicate_jti.errors[:jti], "has already been taken"
  end
end
