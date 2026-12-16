require "test_helper"

class ProjectsTest < ActionDispatch::IntegrationTest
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

  test "listar proyectos devuelve solo los de la organización activa" do
    org = create(:organization)
    otro_org = create(:organization)
    user = login_as_owner(org)

    create(:project, organization: org, name: "Proyecto A")
    create(:project, organization: org, name: "Proyecto B")
    create(:project, organization: otro_org, name: "Proyecto C")

    get projects_path, headers: auth_headers, as: :json
    assert_response :success

    json = response.parsed_body
    assert_equal 2, json.size
    nombres = json.map { |p| p["name"] }
    assert_includes nombres, "Proyecto A"
    assert_includes nombres, "Proyecto B"
    assert_not_includes nombres, "Proyecto C"
  end

  test "no puede listar proyectos sin autenticación" do
    get projects_path, as: :json
    assert_response :unauthorized
  end

  test "ver detalle de proyecto propio" do
    org = create(:organization)
    user = login_as_owner(org)
    project = create(:project, organization: org, name: "Mi Proyecto")

    get project_path(project), headers: auth_headers, as: :json
    assert_response :success
    assert_equal project.id, response.parsed_body["id"]
    assert_equal "Mi Proyecto", response.parsed_body["name"]
  end

  test "no puede ver detalle de proyecto de otra organización" do
    org = create(:organization)
    otro_org = create(:organization)
    proyecto_ajeno = create(:project, organization: otro_org, name: "Proyecto Ajeno")
    user = login_as_owner(org)

    get project_path(proyecto_ajeno), headers: auth_headers, as: :json
    assert_response :not_found
  end

  test "owner puede crear proyecto" do
    org = create(:organization)
    login_as_owner(org)

    assert_difference "Project.count", 1 do
      post projects_path, params: { name: "Nuevo Proyecto", description: "Descripción", status: "active" }, as: :json, headers: auth_headers
    end

    assert_response :created
    json = response.parsed_body
    assert_equal "Nuevo Proyecto", json["name"]
    assert_equal org.id, json["organization_id"]
  end

  test "miembro no puede crear proyecto" do
    org = create(:organization)
    login_as_member(org)

    post projects_path, params: { name: "Proyecto Miembro", status: "active" }, as: :json, headers: auth_headers
    assert_response :forbidden
  end

  test "owner puede actualizar proyecto" do
    org = create(:organization)
    user = login_as_owner(org)
    project = create(:project, organization: org, name: "Nombre Viejo")

    patch project_path(project), params: { name: "Nombre Nuevo" }, as: :json, headers: auth_headers
    assert_response :success
    assert_equal "Nombre Nuevo", response.parsed_body["name"]
  end

  test "miembro no puede actualizar proyecto" do
    org = create(:organization)
    user = login_as_member(org)
    project = create(:project, organization: org, name: "Proyecto")

    patch project_path(project), params: { name: "Nombre Nuevo" }, as: :json, headers: auth_headers
    assert_response :forbidden
  end

  test "owner puede hacer soft delete de proyecto" do
    org = create(:organization)
    user = login_as_owner(org)
    project = create(:project, organization: org)

    delete project_path(project), headers: auth_headers, as: :json
    assert_response :no_content

    project.reload
    assert_not_nil project.deleted_at
  end

  test "miembro no puede eliminar proyecto" do
    org = create(:organization)
    user = login_as_member(org)
    project = create(:project, organization: org)

    delete project_path(project), headers: auth_headers, as: :json
    assert_response :forbidden
  end

  test "proyecto eliminado no aparece en listado" do
    org = create(:organization)
    user = login_as_owner(org)
    activo = create(:project, organization: org, name: "Activo")
    borrado = create(:project, organization: org, name: "Borrado")
    borrado.soft_delete!

    get projects_path, headers: auth_headers, as: :json
    assert_response :success

    json = response.parsed_body
    nombres = json.map { |p| p["name"] }
    assert_includes nombres, "Activo"
    assert_not_includes nombres, "Borrado"
  end

  test "crear proyecto genera registro de auditoría" do
    org = create(:organization)
    user = login_as_owner(org)

    assert_difference "AuditLog.count", 1 do
      post projects_path, params: { name: "Proyecto Aud", status: "active" }, as: :json, headers: auth_headers
    end

    assert_response :created
    log = AuditLog.where(action: "create").last
    assert_not_nil log
    assert_equal user.id, log.actor_id
    assert_equal org.id, log.organization_id
    assert_equal "Project", log.metadata["resource_type"]
  end

  test "actualizar proyecto genera registro de auditoría" do
    org = create(:organization)
    user = login_as_owner(org)
    project = create(:project, organization: org, name: "Nombre Viejo")

    assert_difference "AuditLog.count", 1 do
      patch project_path(project), params: { name: "Nombre Nuevo" }, as: :json, headers: auth_headers
    end

    assert_response :success
    log = AuditLog.where(action: "update").last
    assert_not_nil log
    assert_equal "Nombre Nuevo", log.metadata["name"]
  end

  test "soft delete de proyecto genera registro con action soft_delete" do
    org = create(:organization)
    user = login_as_owner(org)
    project = create(:project, organization: org)

    assert_difference "AuditLog.count", 1 do
      delete project_path(project), headers: auth_headers, as: :json
    end

    assert_response :no_content
    log = AuditLog.where(action: "soft_delete").last
    assert_not_nil log
    assert_equal user.id, log.actor_id
  end

  test "proyecto soft-deleted devuelve 404 con code uniforme en show, update y destroy" do
    org = create(:organization)
    login_as_owner(org)
    project = create(:project, organization: org)
    project.soft_delete!

    get project_path(project), headers: auth_headers, as: :json
    assert_response :not_found
    assert_equal "project_not_found", response.parsed_body["code"]

    patch project_path(project), params: { name: "Revivido" }, headers: auth_headers, as: :json
    assert_response :not_found
    assert_equal "project_not_found", response.parsed_body["code"]

    delete project_path(project), headers: auth_headers, as: :json
    assert_response :not_found
    assert_equal "project_not_found", response.parsed_body["code"]
  end

  test "usuario multi-organización sin org activa recibe 403 organization_required y puede usar X-Organization-Id" do
    org1 = create(:organization, name: "Org 1")
    org2 = create(:organization, name: "Org 2")
    org_ajena = create(:organization, name: "Org Ajena")
    create(:project, organization: org1, name: "Proyecto Org 1")
    create(:project, organization: org2, name: "Proyecto Org 2")

    user = create(:user, password: "TestPassword123!", email_verified: true)
    create(:membership, user: user, organization: org1, role: "owner", state: "active")
    create(:membership, user: user, organization: org2, role: "viewer", state: "active")

    post auth_login_path, params: { email: user.email, password: "TestPassword123!" }, as: :json
    assert_response :success
    @auth_token = response.parsed_body["access_token"]

    # Sin organización activa -> 403 organization_required
    get projects_path, headers: auth_headers, as: :json
    assert_response :forbidden
    assert_equal "organization_required", response.parsed_body["code"]

    # Con header X-Organization-Id válido -> lista solo esa organización
    get projects_path, headers: auth_headers.merge("X-Organization-Id" => org2.id.to_s), as: :json
    assert_response :success
    assert_equal ["Proyecto Org 2"], response.parsed_body.map { |p| p["name"] }

    # Viewer en org2 no puede crear proyectos -> 403 admin_required
    post projects_path,
      params: { name: "No permitido", status: "active" },
      headers: auth_headers.merge("X-Organization-Id" => org2.id.to_s),
      as: :json
    assert_response :forbidden
    assert_equal "admin_required", response.parsed_body["code"]

    # Header X-Organization-Id de organización ajena -> 403 organization_membership_invalid
    get projects_path, headers: auth_headers.merge("X-Organization-Id" => org_ajena.id.to_s), as: :json
    assert_response :forbidden
    assert_equal "organization_membership_invalid", response.parsed_body["code"]
  end

  test "listar proyectos soporta paginación con headers estándar manteniendo array JSON" do
    org = create(:organization)
    login_as_owner(org)
    5.times { |i| create(:project, organization: org, name: "Proyecto #{i + 1}") }

    get projects_path, params: { page: 2, per_page: 2 }, headers: auth_headers, as: :json
    assert_response :success

    json = response.parsed_body
    assert_kind_of Array, json
    assert_equal 2, json.size
    assert_equal "2", response.headers["X-Page"]
    assert_equal "2", response.headers["X-Per-Page"]
    assert_equal "5", response.headers["X-Total-Count"]
    assert_equal "3", response.headers["X-Total-Pages"]
  end

  test "crear proyecto respeta max_projects del plan actual y no cuenta soft-deleted" do
    org = create(:organization, plan: "free")
    login_as_owner(org)

    10.times { |i| create(:project, organization: org, name: "Proyecto #{i + 1}") }

    assert_no_difference "Project.count" do
      post projects_path, params: { name: "Proyecto 11", status: "active" }, headers: auth_headers, as: :json
    end
    assert_response :forbidden
    assert_equal "plan_limit_exceeded", response.parsed_body["code"]

    # Al hacer soft-delete de un proyecto, libera un cupo
    org.projects.first.soft_delete!

    assert_difference "Project.count", 1 do
      post projects_path, params: { name: "Proyecto Permitido", status: "active" }, headers: auth_headers, as: :json
    end
    assert_response :created
  end

  test "plan enterprise no bloquea la creación de proyectos más allá del límite free" do
    org = create(:organization, plan: "enterprise")
    login_as_owner(org)

    10.times { |i| create(:project, organization: org, name: "Ent #{i + 1}") }

    assert_difference "Project.count", 1 do
      post projects_path, params: { name: "Ent 11", status: "active" }, headers: auth_headers, as: :json
    end
    assert_response :created
  end
end
