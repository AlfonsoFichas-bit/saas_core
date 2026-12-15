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

  test "proyecto soft-deleted devuelve 404 en show, update y destroy" do
    org = create(:organization)
    login_as_owner(org)
    project = create(:project, organization: org)
    project.soft_delete!

    get project_path(project), headers: auth_headers, as: :json
    assert_response :not_found

    patch project_path(project), params: { name: "Revivido" }, headers: auth_headers, as: :json
    assert_response :not_found

    delete project_path(project), headers: auth_headers, as: :json
    assert_response :not_found
  end
end
