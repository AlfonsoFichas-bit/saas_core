# frozen_string_literal: true

require "test_helper"

class AuthMeTest < ActionDispatch::IntegrationTest
  test "GET /auth/me sin autenticación devuelve 401 con code uniforme" do
    get auth_me_path, as: :json

    assert_response :unauthorized
    assert_equal "unauthenticated", response.parsed_body["code"]
  end

  test "GET /auth/me devuelve perfil seguro, organización activa y permisos RBAC" do
    org = create(:organization, name: "Acme", slug: "acme", timezone: "UTC")
    user = create(:user, email: "me_owner@ejemplo.com", password: "TestPassword123!", email_verified: true)
    create(:membership, user: user, organization: org, role: "owner", state: "active")

    post auth_login_path, params: { email: user.email, password: "TestPassword123!" }, as: :json
    assert_response :success
    token = response.parsed_body["access_token"]

    get auth_me_path, headers: { "Authorization" => "Bearer #{token}" }, as: :json
    assert_response :success

    json = response.parsed_body
    assert_equal user.id, json.dig("user", "id")
    assert_equal user.email, json.dig("user", "email")
    assert_equal true, json.dig("user", "email_verified")
    assert_nil json.dig("user", "password_digest")

    assert_equal org.id, json.dig("active_organization", "id")
    assert_equal "owner", json.dig("active_organization", "role")
    assert_equal "free", json.dig("active_organization", "plan")
    assert_equal 5, json.dig("active_organization", "plan_limits", "max_members")
    assert_equal 10, json.dig("active_organization", "plan_limits", "max_projects")
    assert_equal false, json.dig("active_organization", "plan_limits", "webhooks_enabled")
    assert_includes json.dig("active_organization", "permissions"), "organizations:delete"
    assert_includes json.dig("active_organization", "permissions"), "audit_logs:read"
    assert_equal 1, json["organizations_count"]
    assert_equal false, json["organization_selection_required"]
  end

  test "GET /auth/me para usuario multi-organización refleja selección pendiente y respeta X-Organization-Id" do
    org1 = create(:organization, name: "Org 1")
    org2 = create(:organization, name: "Org 2")
    user = create(:user, email: "me_multi@ejemplo.com", password: "TestPassword123!", email_verified: true)
    create(:membership, user: user, organization: org1, role: "owner", state: "active")
    create(:membership, user: user, organization: org2, role: "member", state: "active")

    post auth_login_path, params: { email: user.email, password: "TestPassword123!" }, as: :json
    assert_response :success
    token = response.parsed_body["access_token"]

    get auth_me_path, headers: { "Authorization" => "Bearer #{token}" }, as: :json
    assert_response :success
    json = response.parsed_body
    assert_nil json["active_organization"]
    assert_equal 2, json["organizations_count"]
    assert_equal true, json["organization_selection_required"]

    get auth_me_path,
      headers: { "Authorization" => "Bearer #{token}", "X-Organization-Id" => org2.id.to_s },
      as: :json
    assert_response :success
    json_org2 = response.parsed_body
    assert_equal org2.id, json_org2.dig("active_organization", "id")
    assert_equal "member", json_org2.dig("active_organization", "role")
    assert_not_includes json_org2.dig("active_organization", "permissions"), "projects:create"
    assert_equal false, json_org2["organization_selection_required"]
  end

  test "GET /auth/me para usuario sin organizaciones devuelve active_organization nil sin requerir selección" do
    user = create(:user, email: "me_noorg@ejemplo.com", password: "TestPassword123!", email_verified: true)

    post auth_login_path, params: { email: user.email, password: "TestPassword123!" }, as: :json
    assert_response :success
    token = response.parsed_body["access_token"]

    get auth_me_path, headers: { "Authorization" => "Bearer #{token}" }, as: :json
    assert_response :success
    json = response.parsed_body
    assert_nil json["active_organization"]
    assert_equal 0, json["organizations_count"]
    assert_equal false, json["organization_selection_required"]
  end

  test "JSON malformado devuelve 400 con contrato uniforme invalid_json" do
    post auth_login_path,
      params: '{"email": "roto"',
      headers: { "CONTENT_TYPE" => "application/json", "ACCEPT" => "application/json" }

    assert_response :bad_request
    assert_equal "invalid_json", response.parsed_body["code"]
  end
end
