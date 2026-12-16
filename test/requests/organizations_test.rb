require "test_helper"

class OrganizationsTest < ActionDispatch::IntegrationTest
  def login(user)
    post auth_login_path, params: { email: user.email, password: "TestPassword123!" }, as: :json
    assert_response :success
    @auth_token = response.parsed_body["access_token"]
  end

  def auth_headers
    { "Authorization" => "Bearer #{@auth_token}" }
  end

  test "listar organizaciones devuelve solo las del usuario autenticado" do
    user = create(:user, password: "TestPassword123!", email_verified: true)
    org1 = create(:organization, name: "Org A")
    org2 = create(:organization, name: "Org B")
    create(:membership, user: user, organization: org1, role: "owner")
    create(:membership, user: user, organization: org2, role: "member")

    otro_usuario = create(:user, password: "TestPassword123!", email_verified: true)
    org3 = create(:organization, name: "Org C")
    create(:membership, user: otro_usuario, organization: org3, role: "owner")

    login(user)

    get organizations_path, headers: auth_headers, as: :json
    assert_response :success

    json = response.parsed_body
    assert_equal 2, json.size
    nombres = json.map { |o| o["name"] }
    assert_includes nombres, "Org A"
    assert_includes nombres, "Org B"
    assert_not_includes nombres, "Org C"
  end

  test "no puede listar organizaciones sin autenticación" do
    get organizations_path, as: :json
    assert_response :unauthorized
  end

  test "slug debe ser único al crear organización" do
    user = create(:user, password: "TestPassword123!", email_verified: true)
    create(:organization, slug: "slug-existente")
    create(:membership, user: user, organization: create(:organization), role: "owner", state: "active")
    login(user)

    post organizations_path, params: { name: "Test", slug: "slug-existente" }, as: :json, headers: auth_headers
    assert_response :unprocessable_entity
  end

  test "detalle de organización propia es accesible" do
    user = create(:user, password: "TestPassword123!", email_verified: true)
    org = create(:organization)
    create(:membership, user: user, organization: org, role: "admin")
    login(user)

    get organization_path(org), headers: auth_headers, as: :json
    assert_response :success
    assert_equal org.id, response.parsed_body["id"]
  end

  test "no puede ver detalle de organización a la que no pertenece" do
    org_mi = create(:organization)
    org_otra = create(:organization)
    user = create(:user, password: "TestPassword123!", email_verified: true)
    create(:membership, user: user, organization: org_mi, role: "admin")
    login(user)

    get organization_path(org_otra), headers: auth_headers, as: :json
    assert_response :forbidden
  end

  test "switch cambia organización activa en la sesión" do
    user = create(:user, password: "TestPassword123!", email_verified: true)
    org = create(:organization)
    create(:membership, user: user, organization: org, role: "owner")
    login(user)

    post switch_organization_path(org), headers: auth_headers, as: :json
    assert_response :success
    assert_equal org.id, response.parsed_body["organization_id"]
    assert_equal org.slug, response.parsed_body["slug"]
  end

  test "no puede hacer switch a organización a la que no pertenece" do
    org_mi = create(:organization)
    org_otra = create(:organization)
    user = create(:user, password: "TestPassword123!", email_verified: true)
    create(:membership, user: user, organization: org_mi, role: "owner")
    login(user)

    post switch_organization_path(org_otra), headers: auth_headers, as: :json
    assert_response :forbidden
  end

  test "actualizar organización cambia nombre y slug" do
    user = create(:user, password: "TestPassword123!", email_verified: true)
    org = create(:organization)
    create(:membership, user: user, organization: org, role: "owner")
    login(user)

    patch organization_path(org), params: { name: "Nuevo Nombre", slug: "nuevo-slug" }, as: :json, headers: auth_headers
    assert_response :success
    assert_equal "Nuevo Nombre", response.parsed_body["name"]
    assert_equal "nuevo-slug", response.parsed_body["slug"]
  end

  test "soft delete de organización por owner" do
    user = create(:user, password: "TestPassword123!", email_verified: true)
    org = create(:organization)
    create(:membership, user: user, organization: org, role: "owner", state: "active")
    login(user)

    delete organization_path(org), headers: auth_headers, as: :json
    assert_response :no_content

    org.reload
    assert_not_nil org.deleted_at
  end

  test "no owner no puede eliminar organización" do
    user = create(:user, password: "TestPassword123!", email_verified: true)
    org = create(:organization)
    create(:membership, user: user, organization: org, role: "member", state: "active")
    login(user)

    delete organization_path(org), headers: auth_headers, as: :json
    assert_response :forbidden
    assert_nil org.reload.deleted_at
  end

  test "member no puede actualizar organización" do
    user = create(:user, password: "TestPassword123!", email_verified: true)
    org = create(:organization, name: "Original")
    create(:membership, user: user, organization: org, role: "member", state: "active")
    login(user)

    patch organization_path(org), params: { name: "Hackeado" }, headers: auth_headers, as: :json
    assert_response :forbidden
    assert_equal "Original", org.reload.name
  end

  test "switch devuelve nuevo access_token JWT acotado a la nueva organización" do
    user = create(:user, password: "TestPassword123!", email_verified: true)
    org1 = create(:organization, name: "Org 1")
    org2 = create(:organization, name: "Org 2")
    create(:membership, user: user, organization: org1, role: "owner", state: "active")
    create(:membership, user: user, organization: org2, role: "owner", state: "active")
    create(:project, organization: org2, name: "Proyecto Org 2")
    login(user)

    post switch_organization_path(org2), headers: auth_headers, as: :json
    assert_response :success
    new_token = response.parsed_body["access_token"]
    assert_not_nil new_token

    get projects_path, headers: { "Authorization" => "Bearer #{new_token}" }, as: :json
    assert_response :success
    assert_equal ["Proyecto Org 2"], response.parsed_body.map { |p| p["name"] }
  end

  test "listado, detalle y creación exponen plan y plan_limits" do
    user = create(:user, password: "TestPassword123!", email_verified: true)
    org = create(:organization, name: "Org Pro", plan: "pro")
    create(:membership, user: user, organization: org, role: "owner", state: "active")
    login(user)

    get organizations_path, headers: auth_headers, as: :json
    assert_response :success
    assert_equal "pro", response.parsed_body.first["plan"]

    get organization_path(org), headers: auth_headers, as: :json
    assert_response :success
    assert_equal "pro", response.parsed_body["plan"]
    assert_equal 50, response.parsed_body.dig("plan_limits", "max_members")
    assert_equal 100, response.parsed_body.dig("plan_limits", "max_projects")
    assert_equal true, response.parsed_body.dig("plan_limits", "webhooks_enabled")
  end

  test "no permite cambiar el plan por mass-assignment al crear o actualizar organización" do
    user = create(:user, password: "TestPassword123!", email_verified: true)
    org = create(:organization, name: "Org Free", plan: "free")
    create(:membership, user: user, organization: org, role: "owner", state: "active")
    login(user)

    post organizations_path,
      params: { name: "Org Nueva", slug: "org-nueva-plan", plan: "enterprise" },
      headers: auth_headers,
      as: :json
    assert_response :created
    assert_equal "free", response.parsed_body["plan"]
    assert_equal 10, response.parsed_body.dig("plan_limits", "max_projects")
    assert_equal "free", Organization.find(response.parsed_body["id"]).plan

    patch organization_path(org),
      params: { name: "Org Free Editada", plan: "enterprise" },
      headers: auth_headers,
      as: :json
    assert_response :success
    assert_equal "free", response.parsed_body["plan"]
    assert_equal "free", org.reload.plan
  end
end
