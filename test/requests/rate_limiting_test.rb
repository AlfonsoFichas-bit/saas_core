# frozen_string_literal: true

require "test_helper"

class RateLimitingTest < ActionDispatch::IntegrationTest
  setup do
    @previous_cache_store = Rack::Attack.cache.store
    @previous_enabled = Rack::Attack.enabled
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    Rack::Attack.enabled = true
    Rack::Attack.reset!
  end

  teardown do
    Rack::Attack.reset!
    Rack::Attack.cache.store = @previous_cache_store
    Rack::Attack.enabled = @previous_enabled
  end

  test "POST /auth/login devuelve 429 con Retry-After, code y AuditLog al exceder el límite" do
    limit = ENV.fetch("RATE_LIMIT_LOGIN_PER_MINUTE", 5).to_i
    ip_headers = { "REMOTE_ADDR" => "203.0.113.10" }

    limit.times do
      post auth_login_path,
        params: { email: "inexistente@ejemplo.com", password: "WrongPassword1!" },
        headers: ip_headers,
        as: :json
      assert_response :unauthorized
    end

    assert_difference -> { AuditLog.where(action: "rate_limit_exceeded").count }, 1 do
      post auth_login_path,
        params: { email: "inexistente@ejemplo.com", password: "WrongPassword1!" },
        headers: ip_headers,
        as: :json
    end

    assert_response :too_many_requests
    assert_equal "Rate limit exceeded", response.parsed_body["error"]
    assert_equal "rate_limit_exceeded", response.parsed_body["code"]
    assert response.headers["Retry-After"].to_i > 0

    log = AuditLog.where(action: "rate_limit_exceeded").last
    assert_equal "/auth/login", log.metadata["endpoint"]
  end

  test "POST /auth/register devuelve 429 al exceder RATE_LIMIT_REGISTER_PER_HOUR" do
    limit = ENV.fetch("RATE_LIMIT_REGISTER_PER_HOUR", 3).to_i
    ip_headers = { "REMOTE_ADDR" => "203.0.113.11" }

    limit.times do |i|
      post auth_register_path,
        params: { email: "rl_reg_#{i}@ejemplo.com", password: "TestPassword123!" },
        headers: ip_headers,
        as: :json
      assert_response :created
    end

    post auth_register_path,
      params: { email: "rl_reg_blocked@ejemplo.com", password: "TestPassword123!" },
      headers: ip_headers,
      as: :json

    assert_response :too_many_requests
    assert_equal "rate_limit_exceeded", response.parsed_body["code"]
  end

  test "POST /auth/reset_password aplica su propio límite independiente de forgot_password" do
    reset_limit = ENV.fetch("RATE_LIMIT_RESET_PASSWORD_PER_HOUR", 5).to_i
    ip_headers = { "REMOTE_ADDR" => "203.0.113.12" }

    reset_limit.times do
      post auth_reset_password_path,
        params: { reset_token: "invalido", password: "NewPassword123!", password_confirmation: "NewPassword123!" },
        headers: ip_headers,
        as: :json
      assert_response :unprocessable_entity
    end

    post auth_reset_password_path,
      params: { reset_token: "invalido", password: "NewPassword123!", password_confirmation: "NewPassword123!" },
      headers: ip_headers,
      as: :json

    assert_response :too_many_requests
    assert_equal "rate_limit_exceeded", response.parsed_body["code"]
  end

  test "PATCH /auth/password limita por usuario autenticado desde JWT y registra actor en AuditLog" do
    org = create(:organization)
    user = create(:user, email: "rl_pass@ejemplo.com", password: "TestPassword123!", email_verified: true)
    create(:membership, user: user, organization: org, role: "owner", state: "active")
    token = JwtAuthenticatable.encode_access_token(user: user, organization_id: org.id)

    5.times do
      patch auth_password_path,
        params: { current_password: "WrongPassword1!", password: "NewPassword123!", password_confirmation: "NewPassword123!" },
        headers: { "Authorization" => "Bearer #{token}", "REMOTE_ADDR" => "203.0.113.13" },
        as: :json
      assert_response :unauthorized
    end

    patch auth_password_path,
      params: { current_password: "WrongPassword1!", password: "NewPassword123!", password_confirmation: "NewPassword123!" },
      headers: { "Authorization" => "Bearer #{token}", "REMOTE_ADDR" => "203.0.113.14" },
      as: :json

    assert_response :too_many_requests
    assert_equal "rate_limit_exceeded", response.parsed_body["code"]

    log = AuditLog.where(action: "rate_limit_exceeded", actor: user).last
    assert_not_nil log
    assert_equal org.id, log.organization_id
    assert_equal "/auth/password", log.metadata["endpoint"]
  end

  test "POST /organizations/:id/invitations limita por usuario autenticado" do
    org = create(:organization, plan: "pro")
    owner = create(:user, email: "rl_inv@ejemplo.com", password: "TestPassword123!", email_verified: true)
    create(:membership, user: owner, organization: org, role: "owner", state: "active")
    token = JwtAuthenticatable.encode_access_token(user: owner, organization_id: org.id)

    10.times do |i|
      post organization_invitations_path(org),
        params: { email: "inv_rl_#{i}@ejemplo.com", role: "member" },
        headers: { "Authorization" => "Bearer #{token}", "REMOTE_ADDR" => "203.0.113.15" },
        as: :json
      assert_response :created
    end

    post organization_invitations_path(org),
      params: { email: "inv_rl_blocked@ejemplo.com", role: "member" },
      headers: { "Authorization" => "Bearer #{token}", "REMOTE_ADDR" => "203.0.113.16" },
      as: :json

    assert_response :too_many_requests
    assert_equal "rate_limit_exceeded", response.parsed_body["code"]
  end
end
