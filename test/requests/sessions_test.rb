require "test_helper"

class SessionsTest < ActionDispatch::IntegrationTest
  test "login con credenciales válidas devuelve tokens JWT" do
    user = create(:user, password: "TestPassword123!", email_verified: true)
    org = create(:organization)
    create(:membership, user: user, organization: org, role: "owner", state: "active")

    post auth_login_path, params: { email: user.email, password: "TestPassword123!" }, as: :json

    assert_response :success
    json = response.parsed_body
    assert json["access_token"]
    assert json["refresh_token"]
    assert json["expires_in"]
  end

  test "login con contraseña incorrecta devuelve 401" do
    create(:user, email: "test@ejemplo.com", password: "TestPassword123!", email_verified: true)

    post auth_login_path, params: { email: "test@ejemplo.com", password: "mal123" }, as: :json

    assert_response :unauthorized
    assert_equal "Invalid credentials", response.parsed_body["error"]
  end

  test "login con email inexistente devuelve 401" do
    post auth_login_path, params: { email: "noexiste@ejemplo.com", password: "cualquiera" }, as: :json

    assert_response :unauthorized
  end

  test "login sin email verificado devuelve 403" do
    user = create(:user, password: "TestPassword123!", email_verified: false)
    org = create(:organization)
    create(:membership, user: user, organization: org, role: "owner", state: "active")

    post auth_login_path, params: { email: user.email, password: "TestPassword123!" }, as: :json

    assert_response :forbidden
    assert_equal "Email verification required", response.parsed_body["error"]
  end

  test "logout revoca refresh token" do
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
  end
end
