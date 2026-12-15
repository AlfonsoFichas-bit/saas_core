require "test_helper"

class SessionsTest < ActionDispatch::IntegrationTest
  test "login con credenciales válidas devuelve tokens JWT y selecciona única organización" do
    user = create(:user, password: "TestPassword123!", email_verified: true)
    org = create(:organization)
    create(:membership, user: user, organization: org, role: "owner", state: "active")

    post auth_login_path, params: { email: user.email, password: "TestPassword123!" }, as: :json

    assert_response :success
    json = response.parsed_body
    assert json["access_token"]
    assert json["refresh_token"]
    assert json["expires_in"]
    assert_equal org.id, json["organization_id"]
    assert_equal false, json["organization_selection_required"]
  end

  test "login con contraseña incorrecta devuelve 401 con contrato uniforme" do
    create(:user, email: "test@ejemplo.com", password: "TestPassword123!", email_verified: true)

    post auth_login_path, params: { email: "test@ejemplo.com", password: "mal123" }, as: :json

    assert_response :unauthorized
    assert_equal "Invalid credentials", response.parsed_body["error"]
    assert_equal "invalid_credentials", response.parsed_body["code"]
  end

  test "login con email inexistente devuelve 401 con contrato uniforme" do
    post auth_login_path, params: { email: "noexiste@ejemplo.com", password: "cualquiera" }, as: :json

    assert_response :unauthorized
    assert_equal "Invalid credentials", response.parsed_body["error"]
    assert_equal "invalid_credentials", response.parsed_body["code"]
  end

  test "login sin email verificado devuelve 401 genérico y registra razón en auditoría" do
    user = create(:user, password: "TestPassword123!", email_verified: false)
    org = create(:organization)
    create(:membership, user: user, organization: org, role: "owner", state: "active")

    post auth_login_path, params: { email: user.email, password: "TestPassword123!" }, as: :json

    assert_response :unauthorized
    assert_equal "Invalid credentials", response.parsed_body["error"]
    assert_equal "invalid_credentials", response.parsed_body["code"]

    log = AuditLog.where(action: "failed_login", actor: user).last
    assert_not_nil log
    assert_equal "email_not_verified", log.metadata["reason"]
  end

  test "login de usuario multi-organización sin organization_id requiere selección explícita" do
    user = create(:user, password: "TestPassword123!", email_verified: true)
    org1 = create(:organization, name: "Org 1")
    org2 = create(:organization, name: "Org 2")
    create(:membership, user: user, organization: org1, role: "owner", state: "active")
    create(:membership, user: user, organization: org2, role: "admin", state: "active")

    post auth_login_path, params: { email: user.email, password: "TestPassword123!" }, as: :json

    assert_response :success
    json = response.parsed_body
    assert_nil json["organization_id"]
    assert_equal true, json["organization_selection_required"]
  end

  test "login de usuario multi-organización con organization_id o header X-Organization-Id acota el token" do
    user = create(:user, password: "TestPassword123!", email_verified: true)
    org1 = create(:organization, name: "Org 1")
    org2 = create(:organization, name: "Org 2")
    create(:membership, user: user, organization: org1, role: "owner", state: "active")
    create(:membership, user: user, organization: org2, role: "admin", state: "active")

    post auth_login_path, params: { email: user.email, password: "TestPassword123!", organization_id: org2.id }, as: :json
    assert_response :success
    assert_equal org2.id, response.parsed_body["organization_id"]
    assert_equal false, response.parsed_body["organization_selection_required"]

    post auth_login_path,
      params: { email: user.email, password: "TestPassword123!" },
      headers: { "X-Organization-Id" => org1.id.to_s },
      as: :json
    assert_response :success
    assert_equal org1.id, response.parsed_body["organization_id"]
    assert_equal false, response.parsed_body["organization_selection_required"]
  end

  test "login con organization_id sin membresía activa devuelve 403 con code uniforme" do
    user = create(:user, password: "TestPassword123!", email_verified: true)
    org_ajena = create(:organization)

    post auth_login_path, params: { email: user.email, password: "TestPassword123!", organization_id: org_ajena.id }, as: :json

    assert_response :forbidden
    assert_equal "organization_membership_invalid", response.parsed_body["code"]
  end

  test "logout revoca refresh token e impide reutilizarlo" do
    user = create(:user, password: "TestPassword123!", email_verified: true)
    org = create(:organization)
    create(:membership, user: user, organization: org, role: "owner", state: "active")

    post auth_login_path, params: { email: user.email, password: "TestPassword123!" }, as: :json
    assert_response :success

    json = response.parsed_body
    refresh_token = json["refresh_token"]
    access_token = json["access_token"]

    delete auth_logout_path, params: { refresh_token: refresh_token }, headers: { "Authorization" => "Bearer #{access_token}" }, as: :json
    assert_response :no_content

    post auth_refresh_path, params: { refresh_token: refresh_token }, as: :json
    assert_response :unauthorized
    assert_equal "invalid_refresh_token", response.parsed_body["code"]
  end
end
