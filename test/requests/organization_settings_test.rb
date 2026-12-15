require "test_helper"

class OrganizationSettingsTest < ActionDispatch::IntegrationTest
  def login_as_owner(org)
    user = create(:user, password: "TestPassword123!", email_verified: true)
    create(:membership, user: user, organization: org, role: "owner", state: "active")
    post auth_login_path, params: { email: user.email, password: "TestPassword123!" }, as: :json
    assert_response :success
    @auth_token = response.parsed_body["access_token"]
    user
  end

  def login_as_member(org)
    user = create(:user, password: "TestPassword123!", email_verified: true)
    create(:membership, user: user, organization: org, role: "member", state: "active")
    post auth_login_path, params: { email: user.email, password: "TestPassword123!" }, as: :json
    assert_response :success
    @auth_token = response.parsed_body["access_token"]
    user
  end

  def auth_headers
    { "Authorization" => "Bearer #{@auth_token}" }
  end

  test "listar settings de la organización activa incluye defaults del catálogo" do
    org = create(:organization, name: "Mi Org")
    user = login_as_owner(org)

    get organization_settings_path(org), headers: auth_headers, as: :json
    assert_response :success

    json = response.parsed_body
    keys = json.map { |s| s["key"] }
    assert_includes keys, "display_name"
    assert_includes keys, "timezone"
    assert_includes keys, "locale"
    assert_includes keys, "currency"
  end

  test "no puede listar settings sin autenticación" do
    org = create(:organization)
    get organization_settings_path(org), as: :json
    assert_response :unauthorized
  end

  test "no puede listar settings de otra organización" do
    org = create(:organization)
    otro_org = create(:organization)
    user = login_as_owner(org)

    get organization_settings_path(otro_org), headers: auth_headers, as: :json
    assert_response :forbidden
  end

  test "ver detalle de un setting" do
    org = create(:organization)
    user = login_as_owner(org)
    setting = create(:organization_setting, organization: org, key: "timezone", value: "America/Buenos_Aires", value_type: "string")

    get organization_setting_path(org, setting.key), headers: auth_headers, as: :json
    assert_response :success

    json = response.parsed_body
    assert_equal "timezone", json["key"]
    assert_equal "America/Buenos_Aires", json["value"]
  end

  test "owner puede actualizar un setting" do
    org = create(:organization)
    user = login_as_owner(org)
    get organization_settings_path(org), headers: auth_headers, as: :json

    patch organization_setting_path(org, "timezone"), params: { value: "America/Mexico_City" }, as: :json, headers: auth_headers
    assert_response :success

    json = response.parsed_body
    assert_equal "America/Mexico_City", json["value"]
    assert_equal "string", json["value_type"]
  end

  test "owner puede actualizar setting boolean" do
    org = create(:organization)
    user = login_as_owner(org)
    get organization_settings_path(org), headers: auth_headers, as: :json

    patch organization_setting_path(org, "notifications_email_enabled"), params: { value: false }, as: :json, headers: auth_headers
    assert_response :success

    json = response.parsed_body
    assert_equal false, json["value"]
    assert_equal "boolean", json["value_type"]
  end

  test "owner puede actualizar setting JSON" do
    org = create(:organization)
    user = login_as_owner(org)
    get organization_settings_path(org), headers: auth_headers, as: :json

    patch organization_setting_path(org, "features_json"), params: { value: { modulo_a: true, modulo_b: false } }, as: :json, headers: auth_headers
    assert_response :success

    json = response.parsed_body
    assert_equal({ "modulo_a" => true, "modulo_b" => false }, json["value"])
  end

  test "miembro no puede actualizar settings" do
    org = create(:organization)
    user = login_as_member(org)
    get organization_settings_path(org), headers: auth_headers, as: :json

    patch organization_setting_path(org, "timezone"), params: { value: "UTC" }, as: :json, headers: auth_headers
    assert_response :forbidden
  end

  test "no puede actualizar setting con key inválida" do
    org = create(:organization)
    user = login_as_owner(org)
    get organization_settings_path(org), headers: auth_headers, as: :json

    patch organization_setting_path(org, "clave_invalida"), params: { value: "test" }, as: :json, headers: auth_headers
    assert_response :not_found
  end

  test "valida tipo al actualizar setting" do
    org = create(:organization)
    user = login_as_owner(org)
    get organization_settings_path(org), headers: auth_headers, as: :json

    patch organization_setting_path(org, "timezone"), params: { value: 123 }, as: :json, headers: auth_headers
    assert_response :success
  end

  test "valida JSON al actualizar setting features_json" do
    org = create(:organization)
    user = login_as_owner(org)
    get organization_settings_path(org), headers: auth_headers, as: :json

    patch organization_setting_path(org, "features_json"), params: { value: "json-invalido" }, as: :json, headers: auth_headers
    assert_response :unprocessable_entity
    assert_includes response.parsed_body["error"], "JSON inválido"
  end

  test "reset restablece setting a default" do
    org = create(:organization)
    user = login_as_owner(org)
    get organization_settings_path(org), headers: auth_headers, as: :json

    patch organization_setting_path(org, "timezone"), params: { value: "America/Mexico_City" }, as: :json, headers: auth_headers
    assert_response :success

    post reset_organization_setting_path(org, "timezone"), headers: auth_headers, as: :json
    assert_response :success

    json = response.parsed_body
    assert_equal "UTC", json["value"]
  end

  test "reset restablece setting JSON a default vacío" do
    org = create(:organization)
    user = login_as_owner(org)
    get organization_settings_path(org), headers: auth_headers, as: :json

    patch organization_setting_path(org, "features_json"), params: { value: { a: 1 } }, as: :json, headers: auth_headers
    assert_response :success

    post reset_organization_setting_path(org, "features_json"), headers: auth_headers, as: :json
    assert_response :success

    json = response.parsed_body
    assert_equal({}, json["value"])
  end

  test "actualizar setting genera registro de auditoría" do
    org = create(:organization)
    user = login_as_owner(org)
    get organization_settings_path(org), headers: auth_headers, as: :json

    assert_difference "AuditLog.count", 1 do
      patch organization_setting_path(org, "timezone"), params: { value: "America/Bogota" }, as: :json, headers: auth_headers
    end

    assert_response :success
    log = AuditLog.where(action: "update").last
    assert_not_nil log
    assert_equal "OrganizationSetting", log.metadata["resource_type"]
    assert_equal "timezone", log.metadata["key"]
  end

  test "crear setting genera registro de auditoría" do
    org = create(:organization)
    user = login_as_owner(org)
    org.settings.delete_all

    assert_difference "AuditLog.count", 7 do
      get organization_settings_path(org), headers: auth_headers, as: :json
    end

    assert_response :success
    log = AuditLog.where(action: "create").last
    assert_not_nil log
    assert_equal "OrganizationSetting", log.metadata["resource_type"]
  end

  test "actualiza settings de la organización de la URL y no de la org activa del JWT" do
    org_a = create(:organization, name: "Org A")
    org_b = create(:organization, name: "Org B")
    user = create(:user, password: "TestPassword123!", email_verified: true)
    create(:membership, user: user, organization: org_a, role: "owner", state: "active")
    create(:membership, user: user, organization: org_b, role: "owner", state: "active")

    post auth_login_path, params: { email: user.email, password: "TestPassword123!", organization_id: org_a.id }, as: :json
    @auth_token = response.parsed_body["access_token"]

    get organization_settings_path(org_b), headers: auth_headers, as: :json
    assert_response :success

    patch organization_setting_path(org_b, "timezone"), params: { value: "America/Lima" }, headers: auth_headers, as: :json
    assert_response :success
    assert_equal org_b.id, response.parsed_body["organization_id"]
    assert_equal "America/Lima", OrganizationSetting.get(org_b, "timezone").typed_value
    assert_equal "UTC", OrganizationSetting.get(org_a, "timezone").typed_value
  end

  test "webhooks_secret se enmascara para owner, se oculta para member y se redacta en audit_logs" do
    org = create(:organization)
    login_as_owner(org)

    patch organization_setting_path(org, "webhooks_secret"), params: { value: "whsec_super_secreto_123" }, headers: auth_headers, as: :json
    assert_response :success
    assert_equal "••••••••", response.parsed_body["value"]
    assert_equal true, response.parsed_body["secret"]

    log = AuditLog.where(organization: org).where("metadata LIKE ?", "%webhooks_secret%").last
    assert_not_nil log
    assert_not_includes log.metadata.to_s, "whsec_super_secreto_123"

    login_as_member(org)
    get organization_settings_path(org), headers: auth_headers, as: :json
    assert_response :success
    assert_not_includes response.parsed_body.map { |s| s["key"] }, "webhooks_secret"

    get organization_setting_path(org, "webhooks_secret"), headers: auth_headers, as: :json
    assert_response :forbidden
  end

  test "webhooks_url rechaza URLs inseguras o internas y acepta HTTPS externo" do
    org = create(:organization)
    login_as_owner(org)

    ["http://example.com/hook", "https://localhost/hook", "https://127.0.0.1/hook", "https://169.254.169.254/latest", "javascript:alert(1)"].each do |bad_url|
      patch organization_setting_path(org, "webhooks_url"), params: { value: bad_url }, headers: auth_headers, as: :json
      assert_response :unprocessable_entity, "Expected #{bad_url} to be rejected"
    end

    patch organization_setting_path(org, "webhooks_url"), params: { value: "https://hooks.example.com/events" }, headers: auth_headers, as: :json
    assert_response :success
    assert_equal "https://hooks.example.com/events", response.parsed_body["value"]
  end
end
