# frozen_string_literal: true

require "test_helper"

class OrganizationAuditLogsTest < ActionDispatch::IntegrationTest
  def login_with_role(org, role:)
    user = create(:user, password: "TestPassword123!", email_verified: true)
    create(:membership, user: user, organization: org, role: role, state: "active")
    post auth_login_path, params: { email: user.email, password: "TestPassword123!", organization_id: org.id }, as: :json
    assert_response :success
    token = response.parsed_body["access_token"]
    [user, { "Authorization" => "Bearer #{token}" }]
  end

  test "requiere autenticación para consultar audit_logs" do
    org = create(:organization)

    get organization_audit_logs_path(org), as: :json
    assert_response :unauthorized
    assert_equal "unauthenticated", response.parsed_body["code"]
  end

  test "usuario externo recibe 403 organization_forbidden" do
    org = create(:organization)
    otra_org = create(:organization)
    _user, headers = login_with_role(otra_org, role: "owner")

    get organization_audit_logs_path(org), headers: headers, as: :json
    assert_response :forbidden
    assert_equal "organization_forbidden", response.parsed_body["code"]
  end

  test "member y viewer no pueden leer audit_logs (403 admin_required)" do
    org = create(:organization)

    %w[member viewer].each do |role|
      _user, headers = login_with_role(org, role: role)
      get organization_audit_logs_path(org), headers: headers, as: :json
      assert_response :forbidden
      assert_equal "admin_required", response.parsed_body["code"]
    end
  end

  test "owner y admin ven solo los audit_logs de su organización ordenados del más reciente al más antiguo" do
    org = create(:organization)
    otra_org = create(:organization)
    owner, owner_headers = login_with_role(org, role: "owner")
    _admin, admin_headers = login_with_role(org, role: "admin")

    AuditLog.delete_all

    older = AuditLog.create!(action: "update", actor: owner, organization: org, metadata: { step: 1 }, created_at: 2.hours.ago)
    newer = AuditLog.create!(action: "login", actor: owner, organization: org, metadata: { step: 2 }, created_at: 1.hour.ago)
    AuditLog.create!(action: "login", actor: owner, organization: otra_org, metadata: { secret: "ajeno" })
    AuditLog.create!(action: "failed_login", actor: nil, organization: nil, metadata: { ip: "1.2.3.4" })

    [owner_headers, admin_headers].each do |headers|
      get organization_audit_logs_path(org), headers: headers, as: :json
      assert_response :success

      json = response.parsed_body
      assert_equal [newer.id, older.id], json["data"].map { |l| l["id"] }
      assert_equal owner.email, json["data"].first["actor_email"]
      assert_equal 2, json.dig("meta", "total_count")
      assert_equal 1, json.dig("meta", "page")
      assert_equal 25, json.dig("meta", "per_page")
      assert_equal 1, json.dig("meta", "total_pages")
      assert_equal "2", response.headers["X-Total-Count"]
      assert_equal "1", response.headers["X-Page"]
    end
  end

  test "soporta paginación, clamps de per_page y filtros por event, action, actor_id y rango de fechas" do
    org = create(:organization)
    owner, headers = login_with_role(org, role: "owner")
    otro_actor = create(:user, email: "otro_actor@ejemplo.com")

    AuditLog.delete_all

    t1 = Time.utc(2026, 3, 10, 10, 0, 0)
    t2 = Time.utc(2026, 3, 11, 10, 0, 0)
    t3 = Time.utc(2026, 3, 12, 10, 0, 0)

    log1 = AuditLog.create!(action: "create", actor: owner, organization: org, metadata: {}, created_at: t1)
    log2 = AuditLog.create!(action: "update", actor: otro_actor, organization: org, metadata: {}, created_at: t2)
    log3 = AuditLog.create!(action: "create", actor: owner, organization: org, metadata: {}, created_at: t3)

    # Paginación básica
    get organization_audit_logs_path(org), params: { page: 2, per_page: 2 }, headers: headers, as: :json
    assert_response :success
    assert_equal [log1.id], response.parsed_body["data"].map { |l| l["id"] }
    assert_equal 2, response.parsed_body.dig("meta", "page")
    assert_equal 2, response.parsed_body.dig("meta", "per_page")
    assert_equal 3, response.parsed_body.dig("meta", "total_count")
    assert_equal 2, response.parsed_body.dig("meta", "total_pages")

    # Clamp per_page máximo a 100
    get organization_audit_logs_path(org), params: { per_page: 500 }, headers: headers, as: :json
    assert_response :success
    assert_equal 100, response.parsed_body.dig("meta", "per_page")

    # Filtro por event y por query param action (sin colisionar con params[:action] de Rails)
    get organization_audit_logs_path(org), params: { event: "update" }, headers: headers, as: :json
    assert_response :success
    assert_equal [log2.id], response.parsed_body["data"].map { |l| l["id"] }

    get "#{organization_audit_logs_path(org)}?action=create", headers: headers, as: :json
    assert_response :success
    assert_equal [log3.id, log1.id], response.parsed_body["data"].map { |l| l["id"] }

    # Filtro por actor_id
    get organization_audit_logs_path(org), params: { actor_id: otro_actor.id }, headers: headers, as: :json
    assert_response :success
    assert_equal [log2.id], response.parsed_body["data"].map { |l| l["id"] }

    # Filtro por from y to (ISO-8601)
    get organization_audit_logs_path(org),
      params: { from: "2026-03-11T00:00:00Z", to: "2026-03-11T23:59:59Z" },
      headers: headers,
      as: :json
    assert_response :success
    assert_equal [log2.id], response.parsed_body["data"].map { |l| l["id"] }
  end

  test "rechaza actor_id no numérico y fechas inválidas con 422 uniforme" do
    org = create(:organization)
    _owner, headers = login_with_role(org, role: "owner")

    get organization_audit_logs_path(org), params: { actor_id: "abc" }, headers: headers, as: :json
    assert_response :unprocessable_entity
    assert_equal "invalid_filter", response.parsed_body["code"]

    get organization_audit_logs_path(org), params: { from: "fecha-mala" }, headers: headers, as: :json
    assert_response :unprocessable_entity
    assert_equal "invalid_date_format", response.parsed_body["code"]
  end

  test "organización inexistente o soft-deleted devuelve 404 organization_not_found" do
    org_activa = create(:organization)
    org_borrada = create(:organization)
    org_borrada.soft_delete!
    _owner, headers = login_with_role(org_activa, role: "owner")

    get organization_audit_logs_path(org_borrada), headers: headers, as: :json
    assert_response :not_found
    assert_equal "organization_not_found", response.parsed_body["code"]

    get organization_audit_logs_path(999_999), headers: headers, as: :json
    assert_response :not_found
    assert_equal "organization_not_found", response.parsed_body["code"]
  end
end
