require "test_helper"

class AuditoriaRequestTest < ActionDispatch::IntegrationTest
  def login_as_owner(org)
    user = create(:user, password: "TestPassword123!", email_verified: true)
    create(:membership, user: user, organization: org, role: "owner", state: "active")
    post auth_login_path, params: { email: user.email, password: "TestPassword123!" }, as: :json
    assert_response :success
    @auth_token = response.parsed_body["access_token"]
    user
  end

  def auth_headers
    { "Authorization" => "Bearer #{@auth_token}" }
  end

  test "crear organización genera registro de auditoría con action create" do
    user = create(:user, password: "TestPassword123!", email_verified: true)
    org = create(:organization)
    create(:membership, user: user, organization: org, role: "owner", state: "active")
    post auth_login_path, params: { email: user.email, password: "TestPassword123!" }, as: :json
    assert_response :success
    @auth_token = response.parsed_body["access_token"]

    post organizations_path, params: { name: "Org Test", slug: "org-test", timezone: "UTC" }, as: :json, headers: auth_headers
    assert_response :created

    log = AuditLog.where(action: "create").where("metadata LIKE ?", "%Organization%").last
    assert_not_nil log
    assert_equal user.id, log.actor_id
    assert_equal "org-test", log.metadata["slug"]
  end

  test "actualizar organización genera registro de auditoría con action update" do
    org = create(:organization)
    user = login_as_owner(org)

    patch organization_path(org), params: { name: "Nombre Actualizado" }, as: :json, headers: auth_headers
    assert_response :success

    log = AuditLog.where(action: "update", organization: org).last
    assert_not_nil log
    assert_equal user.id, log.actor_id
  end

  test "soft delete de organización genera registro con action soft_delete" do
    org = create(:organization)
    user = login_as_owner(org)

    delete organization_path(org), headers: auth_headers, as: :json
    assert_response :no_content

    log = AuditLog.where(action: "soft_delete", organization: org).last
    assert_not_nil log
    assert_equal user.id, log.actor_id
  end

  test "cambiar rol genera registro con action cambiar_rol" do
    org = create(:organization)
    user = login_as_owner(org)
    miembro = create(:user, email: "miembro-rol@ejemplo.com", password: "TestPassword123!", email_verified: true)
    membresia = create(:membership, user: miembro, organization: org, role: "member", state: "active")

    patch organization_membership_path(org, membresia), params: { role: "admin" }, as: :json, headers: auth_headers
    assert_response :success

    log = AuditLog.where(action: "cambiar_rol", organization: org).last
    assert_not_nil log
    assert_equal user.id, log.actor_id
    assert_equal "admin", log.metadata["role"]
  end

  test "suspender miembro genera registro con action suspender_miembro" do
    org = create(:organization)
    user = login_as_owner(org)
    miembro = create(:user, email: "miembro-suspender@ejemplo.com", password: "TestPassword123!", email_verified: true)
    membresia = create(:membership, user: miembro, organization: org, role: "member", state: "active")

    patch organization_membership_path(org, membresia), params: { state: "suspended" }, as: :json, headers: auth_headers
    assert_response :success

    log = AuditLog.where(action: "suspender_miembro", organization: org).last
    assert_not_nil log
    assert_equal "suspended", log.metadata["state"]
  end

  test "transferir ownership genera registro con action transfer_ownership" do
    org = create(:organization)
    user = login_as_owner(org)
    nuevo_owner = create(:user, email: "nuevo-owner-aud@ejemplo.com", password: "TestPassword123!", email_verified: true)
    create(:membership, user: nuevo_owner, organization: org, role: "admin", state: "active")

    post transfer_ownership_organization_path(org), params: { new_owner_id: nuevo_owner.id }, as: :json, headers: auth_headers
    assert_response :success

    log = AuditLog.where(action: "transfer_ownership", organization: org).last
    assert_not_nil log
    assert_equal user.id, log.actor_id
    assert_equal org.id, log.metadata["resource_id"]
    assert_equal nuevo_owner.id, log.metadata["to_user_id"]
  end

  test "aceptar invitación genera registro con action aceptar_invitacion" do
    org = create(:organization)
    owner = login_as_owner(org)
    invitacion = create(:invitation, organization: org, email: "invitado-aud@ejemplo.com", role: "member", invited_by: owner)

    otro_org = create(:organization)
    invitado = create(:user, email: "invitado-aud@ejemplo.com", password: "TestPassword123!", email_verified: true)
    create(:membership, user: invitado, organization: otro_org, role: "member", state: "active")
    post auth_login_path, params: { email: invitado.email, password: "TestPassword123!" }, as: :json
    @auth_token = response.parsed_body["access_token"]
    assert_response :success

    post accept_invitation_path(token: invitacion.raw_token), headers: auth_headers, as: :json
    assert_response :success

    log = AuditLog.where(action: "aceptar_invitacion", organization: org).last
    assert_not_nil log
    assert_equal invitado.id, log.actor_id
    assert_equal "invitado-aud@ejemplo.com", log.metadata["email"]
    assert_equal "member", log.metadata["role"]
  end

  test "registro de auditoría incluye actor_id y organization_id correctos" do
    org = create(:organization)
    user = login_as_owner(org)

    post organizations_path, params: { name: "Org Aud", slug: "org-aud", timezone: "UTC" }, as: :json, headers: auth_headers

    log = AuditLog.where(action: "create").where("metadata LIKE ?", "%org-aud%").last
    assert_not_nil log
    assert_equal user.id, log.actor_id
    assert_equal log.metadata["resource_id"], log.organization_id
  end
end
