require "test_helper"

class MembershipsTest < ActionDispatch::IntegrationTest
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

  test "listar miembros de una organización" do
    org = create(:organization)
    owner = login_as_owner(org)
    create(:membership, user: create(:user, email: "miembro@ejemplo.com", password: "TestPassword123!", email_verified: true), organization: org, role: "member")

    get organization_memberships_path(org), headers: auth_headers, as: :json
    assert_response :success

    json = response.parsed_body
    assert_equal 2, json.size
    roles = json.map { |m| m["role"] }
    assert_includes roles, "owner"
    assert_includes roles, "member"
  end

  test "no miembro no puede listar membresías de otra organización" do
    org = create(:organization)
    otro_usuario = create(:user, password: "TestPassword123!", email_verified: true)
    create(:membership, user: otro_usuario, organization: create(:organization), role: "member", state: "active")
    post auth_login_path, params: { email: otro_usuario.email, password: "TestPassword123!" }, as: :json
    assert_response :success
    @auth_token = response.parsed_body["access_token"]

    get organization_memberships_path(org), headers: auth_headers, as: :json
    assert_response :forbidden
  end

  test "owner puede cambiar rol de un miembro a admin" do
    org = create(:organization)
    login_as_owner(org)
    miembro = create(:user, email: "miembro@ejemplo.com", password: "TestPassword123!", email_verified: true)
    membresia = create(:membership, user: miembro, organization: org, role: "member", state: "active")

    patch organization_membership_path(org, membresia), params: { role: "admin" }, as: :json, headers: auth_headers
    assert_response :success
    assert_equal "admin", response.parsed_body["role"]
  end

  test "member no puede cambiar rol de otro miembro" do
    org = create(:organization)
    login_as_member(org)
    otro_miembro = create(:user, email: "otro@ejemplo.com", password: "TestPassword123!", email_verified: true)
    membresia = create(:membership, user: otro_miembro, organization: org, role: "member", state: "active")

    patch organization_membership_path(org, membresia), params: { role: "admin" }, as: :json, headers: auth_headers
    assert_response :forbidden
  end

  test "no puede degradar al único owner" do
    org = create(:organization)
    login_as_owner(org)
    membresia_owner = org.memberships.find_by(role: "owner")

    patch organization_membership_path(org, membresia_owner), params: { role: "member" }, as: :json, headers: auth_headers
    assert_response :forbidden
    assert_includes response.parsed_body["error"], "no puedes gestionar esta membresía"
  end

  test "owner puede suspender un miembro" do
    org = create(:organization)
    login_as_owner(org)
    miembro = create(:user, email: "suspendido@ejemplo.com", password: "TestPassword123!", email_verified: true)
    membresia = create(:membership, user: miembro, organization: org, role: "member", state: "active")

    patch organization_membership_path(org, membresia), params: { state: "suspended" }, as: :json, headers: auth_headers
    assert_response :success
    assert_equal "suspended", response.parsed_body["state"]
  end

  test "owner puede expulsar un miembro (no el único owner)" do
    org = create(:organization)
    login_as_owner(org)
    otro_owner = create(:user, email: "otro-owner@ejemplo.com", password: "TestPassword123!", email_verified: true)
    create(:membership, user: otro_owner, organization: org, role: "owner", state: "active")

    miembro = create(:user, email: "expulsado@ejemplo.com", password: "TestPassword123!", email_verified: true)
    membresia = create(:membership, user: miembro, organization: org, role: "member", state: "active")

    delete organization_membership_path(org, membresia), headers: auth_headers, as: :json
    assert_response :no_content

    membresia.reload
    assert_equal "suspended", membresia.state
  end

  test "no puede expulsar al único owner" do
    org = create(:organization)
    login_as_owner(org)
    membresia_owner = org.memberships.find_by(role: "owner")

    delete organization_membership_path(org, membresia_owner), headers: auth_headers, as: :json
    assert_response :forbidden
    assert_includes response.parsed_body["error"], "no puedes gestionar esta membresía"
  end

  test "miembro puede abandonar organización si no es el único owner" do
    org = create(:organization)
    otro_owner = create(:user, email: "otro-owner2@ejemplo.com", password: "TestPassword123!", email_verified: true)
    create(:membership, user: otro_owner, organization: org, role: "owner", state: "active")

    miembro = create(:user, email: "abandona@ejemplo.com", password: "TestPassword123!", email_verified: true)
    create(:membership, user: miembro, organization: org, role: "member", state: "active")

    post auth_login_path, params: { email: miembro.email, password: "TestPassword123!" }, as: :json
    assert_response :success
    @auth_token = response.parsed_body["access_token"]

    post leave_organization_path(org), headers: auth_headers, as: :json
    assert_response :no_content

    membresia = miembro.memberships.find_by(organization: org)
    assert_equal "suspended", membresia.state
  end

  test "único owner no puede abandonar organización" do
    org = create(:organization)
    owner = create(:user, email: "unico-owner@ejemplo.com", password: "TestPassword123!", email_verified: true)
    create(:membership, user: owner, organization: org, role: "owner", state: "active")

    post auth_login_path, params: { email: owner.email, password: "TestPassword123!" }, as: :json
    assert_response :success
    @auth_token = response.parsed_body["access_token"]

    post leave_organization_path(org), headers: auth_headers, as: :json
    assert_response :forbidden
    assert_includes response.parsed_body["error"], "único owner"
  end

  test "transferir ownership de owner a admin" do
    org = create(:organization)
    usuario_actual = login_as_owner(org)
    nuevo_owner = create(:user, email: "nuevo-owner@ejemplo.com", password: "TestPassword123!", email_verified: true)
    create(:membership, user: nuevo_owner, organization: org, role: "admin", state: "active")

    post transfer_ownership_organization_path(org), params: { new_owner_id: nuevo_owner.id }, as: :json, headers: auth_headers
    assert_response :success
    assert_equal "propiedad transferida", response.parsed_body["message"]

    usuario_actual.reload
    assert_equal "admin", usuario_actual.membership_for(org).role
    nuevo_owner.reload
    assert_equal "owner", nuevo_owner.membership_for(org).role
  end

  test "no puede transferir ownership a alguien que no es admin" do
    org = create(:organization)
    login_as_owner(org)
    miembro = create(:user, email: "solo-miembro@ejemplo.com", password: "TestPassword123!", email_verified: true)
    create(:membership, user: miembro, organization: org, role: "member", state: "active")

    post transfer_ownership_organization_path(org), params: { new_owner_id: miembro.id }, as: :json, headers: auth_headers
    assert_response :unprocessable_entity
  end

  test "admin no puede promover a un miembro a owner" do
    org = create(:organization)
    admin = create(:user, email: "admin-esc@ejemplo.com", password: "TestPassword123!", email_verified: true)
    create(:membership, user: admin, organization: org, role: "admin", state: "active")
    miembro = create(:user, email: "miembro-esc@ejemplo.com", password: "TestPassword123!", email_verified: true)
    membresia = create(:membership, user: miembro, organization: org, role: "member", state: "active")

    post auth_login_path, params: { email: admin.email, password: "TestPassword123!" }, as: :json
    @auth_token = response.parsed_body["access_token"]

    patch organization_membership_path(org, membresia), params: { role: "owner" }, as: :json, headers: auth_headers
    assert_response :forbidden
    assert_equal "member", membresia.reload.role
  end

  test "owner único puede gestionar admin y viewer" do
    org = create(:organization)
    login_as_owner(org)
    admin = create(:user, email: "admin-gest@ejemplo.com", password: "TestPassword123!", email_verified: true)
    membresia_admin = create(:membership, user: admin, organization: org, role: "admin", state: "active")
    viewer = create(:user, email: "viewer-gest@ejemplo.com", password: "TestPassword123!", email_verified: true)
    membresia_viewer = create(:membership, user: viewer, organization: org, role: "viewer", state: "active")

    patch organization_membership_path(org, membresia_admin), params: { role: "member" }, as: :json, headers: auth_headers
    assert_response :success
    assert_equal "member", membresia_admin.reload.role

    patch organization_membership_path(org, membresia_viewer), params: { role: "member" }, as: :json, headers: auth_headers
    assert_response :success
    assert_equal "member", membresia_viewer.reload.role
  end

  test "listar miembros soporta paginación con headers estándar" do
    org = create(:organization, plan: "pro")
    login_as_owner(org)
    4.times do |i|
      create(:membership, user: create(:user, email: "pag_mem_#{i}@ejemplo.com"), organization: org, role: "member", state: "active")
    end

    get organization_memberships_path(org), params: { page: 2, per_page: 2 }, headers: auth_headers, as: :json
    assert_response :success

    json = response.parsed_body
    assert_kind_of Array, json
    assert_equal 2, json.size
    assert_equal "2", response.headers["X-Page"]
    assert_equal "2", response.headers["X-Per-Page"]
    assert_equal "5", response.headers["X-Total-Count"]
    assert_equal "3", response.headers["X-Total-Pages"]
  end

  test "no permite reactivar miembro suspendido si la organización alcanzó max_members" do
    org = create(:organization, plan: "free")
    login_as_owner(org)
    # 1 owner + 4 miembros activos = 5 (límite del plan free)
    4.times do |i|
      create(:membership, user: create(:user, email: "activo_#{i}@ejemplo.com"), organization: org, role: "member", state: "active")
    end
    suspendido = create(:membership, user: create(:user, email: "susp@ejemplo.com"), organization: org, role: "member", state: "suspended")

    patch organization_membership_path(org, suspendido), params: { state: "active" }, headers: auth_headers, as: :json
    assert_response :forbidden
    assert_equal "plan_limit_exceeded", response.parsed_body["code"]
    assert_equal "suspended", suspendido.reload.state
  end
end
