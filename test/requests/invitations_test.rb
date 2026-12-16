require "test_helper"

class InvitationsTest < ActionDispatch::IntegrationTest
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

  test "owner puede crear invitación por email con rol y envía correo sin exponer token" do
    org = create(:organization, name: "Org Invitación")
    login_as_owner(org)

    assert_difference ["Invitation.count", "ActionMailer::Base.deliveries.size"], 1 do
      post organization_invitations_path(org), params: { email: "nuevo@ejemplo.com", role: "member" }, as: :json, headers: auth_headers
    end

    assert_response :created
    json = response.parsed_body
    assert_equal "nuevo@ejemplo.com", json["email"]
    assert_equal "member", json["role"]
    assert_not_nil json["expires_at"]
    assert_nil json["token"]
    assert_nil json["raw_token"]

    email = ActionMailer::Base.deliveries.last
    assert_equal ["nuevo@ejemplo.com"], email.to
    assert_includes email.subject, "Org Invitación"
    assert_includes email.text_part.body.to_s, "/invitations/accept?token="
  end

  test "miembro no puede crear invitación" do
    org = create(:organization)
    login_as_member(org)

    post organization_invitations_path(org), params: { email: "nuevo@ejemplo.com", role: "member" }, as: :json, headers: auth_headers
    assert_response :forbidden
  end

  test "no se puede invitar al mismo email dos veces con invitación pendiente" do
    org = create(:organization)
    login_as_owner(org)

    post organization_invitations_path(org), params: { email: "dup@ejemplo.com", role: "member" }, as: :json, headers: auth_headers
    assert_response :created

    post organization_invitations_path(org), params: { email: "dup@ejemplo.com", role: "member" }, as: :json, headers: auth_headers
    assert_response :unprocessable_entity
    assert_includes response.parsed_body["error"], "ya existe una invitación pendiente para este email"
  end

  test "listar invitaciones pendientes" do
    org = create(:organization)
    owner = login_as_owner(org)
    create(:invitation, organization: org, email: "invitado1@ejemplo.com", role: "member", invited_by: owner)
    create(:invitation, organization: org, email: "invitado2@ejemplo.com", role: "admin", invited_by: owner, accepted_at: Time.current)

    get organization_invitations_path(org), headers: auth_headers, as: :json
    assert_response :success

    json = response.parsed_body
    assert_equal 1, json.size
    assert_equal "invitado1@ejemplo.com", json.first["email"]
  end

  test "aceptar invitación crea membresía si el usuario ya existe" do
    org = create(:organization)
    owner = login_as_owner(org)
    invitacion = create(:invitation, organization: org, email: "invitado@ejemplo.com", role: "member", invited_by: owner)

    # Crear usuario invitado con membresía en otra organización para poder hacer login
    otro_org = create(:organization)
    invitado = create(:user, email: "invitado@ejemplo.com", password: "TestPassword123!", email_verified: true)
    create(:membership, user: invitado, organization: otro_org, role: "member", state: "active")
    post auth_login_path, params: { email: invitado.email, password: "TestPassword123!" }, as: :json
    @auth_token = response.parsed_body["access_token"]
    assert_response :success

    post accept_invitation_path(token: invitacion.raw_token), headers: auth_headers, as: :json
    assert_response :success
    assert_equal "invitación aceptada", response.parsed_body["message"]
    assert_equal "member", response.parsed_body["role"]

    invitacion.reload
    assert_not_nil invitacion.accepted_at

    assert miembro = org.memberships.find_by(user: invitado)
    assert_equal "member", miembro.role
    assert_equal "active", miembro.state
  end

  test "no se puede aceptar invitación expirada" do
    org = create(:organization)
    invitacion = create(:invitation, organization: org, email: "expirado@ejemplo.com", role: "member")
    invitacion.update_columns(expires_at: 1.hour.ago)
    otro_org = create(:organization)
    usuario = create(:user, email: "expirado@ejemplo.com", password: "TestPassword123!", email_verified: true)
    create(:membership, user: usuario, organization: otro_org, role: "member", state: "active")
    post auth_login_path, params: { email: usuario.email, password: "TestPassword123!" }, as: :json
    @auth_token = response.parsed_body["access_token"]
    assert_response :success

    post accept_invitation_path(token: invitacion.raw_token), headers: auth_headers, as: :json
    assert_response :unprocessable_entity
    assert_equal "invitación expirada", response.parsed_body["error"]
    assert_equal "invitation_expired", response.parsed_body["code"]
  end

  test "no se puede aceptar invitación ya aceptada" do
    org = create(:organization)
    invitacion = create(:invitation, organization: org, email: "ya@ejemplo.com", role: "member", accepted_at: Time.current)
    otro_org = create(:organization)
    usuario = create(:user, email: "ya@ejemplo.com", password: "TestPassword123!", email_verified: true)
    create(:membership, user: usuario, organization: otro_org, role: "member", state: "active")
    post auth_login_path, params: { email: usuario.email, password: "TestPassword123!" }, as: :json
    @auth_token = response.parsed_body["access_token"]
    assert_response :success

    post accept_invitation_path(token: invitacion.raw_token), headers: auth_headers, as: :json
    assert_response :unprocessable_entity
    assert_equal "invitación ya aceptada", response.parsed_body["error"]
    assert_equal "invitation_already_accepted", response.parsed_body["code"]
  end

  test "owner puede revocar invitación pendiente" do
    org = create(:organization)
    owner = login_as_owner(org)
    invitacion = create(:invitation, organization: org, email: "revocar@ejemplo.com", role: "member", invited_by: owner)

    delete organization_invitation_path(org, invitacion), headers: auth_headers, as: :json
    assert_response :no_content

    assert_not Invitation.find_by(id: invitacion.id)
  end

  test "invitación con token inexistente devuelve 404 con code uniforme" do
    otro_org = create(:organization)
    usuario = create(:user, email: "cualquiera@ejemplo.com", password: "TestPassword123!", email_verified: true)
    create(:membership, user: usuario, organization: otro_org, role: "member", state: "active")
    post auth_login_path, params: { email: usuario.email, password: "TestPassword123!" }, as: :json
    @auth_token = response.parsed_body["access_token"]
    assert_response :success

    post accept_invitation_path(token: "token-inexistente"), headers: auth_headers, as: :json
    assert_response :not_found
    assert_equal "invitation_not_found", response.parsed_body["code"]
  end

  test "usuario externo no puede listar invitaciones de otra organización" do
    org = create(:organization)
    owner = login_as_owner(org)
    create(:invitation, organization: org, email: "privado@ejemplo.com", role: "member", invited_by: owner)

    otra_org = create(:organization)
    login_as_owner(otra_org)

    get organization_invitations_path(org), headers: auth_headers, as: :json
    assert_response :forbidden
    assert_equal "admin_required", response.parsed_body["code"]
  end

  test "admin no puede invitar con rol owner" do
    org = create(:organization)
    admin = create(:user, password: "TestPassword123!", email_verified: true)
    create(:membership, user: admin, organization: org, role: "admin", state: "active")
    post auth_login_path, params: { email: admin.email, password: "TestPassword123!" }, as: :json
    @auth_token = response.parsed_body["access_token"]

    post organization_invitations_path(org), params: { email: "escalado@ejemplo.com", role: "owner" }, headers: auth_headers, as: :json
    assert_response :forbidden
    assert_equal "role_assignment_forbidden", response.parsed_body["code"]
  end

  test "otro usuario con email distinto no puede aceptar invitación ajena" do
    org = create(:organization)
    owner = login_as_owner(org)
    invitacion = create(:invitation, organization: org, email: "destinatario@ejemplo.com", role: "admin", invited_by: owner)

    atacante = create(:user, email: "atacante@ejemplo.com", password: "TestPassword123!", email_verified: true)
    post auth_login_path, params: { email: atacante.email, password: "TestPassword123!" }, as: :json
    @auth_token = response.parsed_body["access_token"]

    post accept_invitation_path(token: invitacion.raw_token), headers: auth_headers, as: :json
    assert_response :forbidden
    assert_equal "invitation_email_mismatch", response.parsed_body["code"]
    assert_nil invitacion.reload.accepted_at
  end

  test "aceptar invitación reactiva membresía suspendida con el rol invitado" do
    org = create(:organization)
    owner = login_as_owner(org)
    usuario = create(:user, email: "reactivado@ejemplo.com", password: "TestPassword123!", email_verified: true)
    membresia = create(:membership, user: usuario, organization: org, role: "viewer", state: "suspended")
    invitacion = create(:invitation, organization: org, email: usuario.email, role: "admin", invited_by: owner)

    post auth_login_path, params: { email: usuario.email, password: "TestPassword123!" }, as: :json
    assert_response :success
    @auth_token = response.parsed_body["access_token"]

    post accept_invitation_path(token: invitacion.raw_token), headers: auth_headers, as: :json
    assert_response :success
    assert_equal "admin", response.parsed_body["role"]

    membresia.reload
    assert_equal "active", membresia.state
    assert_equal "admin", membresia.role
  end

  test "flujo completo: crear invitación envía correo y el usuario invitado acepta usando el token del email" do
    org = create(:organization, name: "Equipo Alpha")
    login_as_owner(org)
    invitado = create(:user, email: "flujo_inv@ejemplo.com", password: "TestPassword123!", email_verified: true)

    assert_difference "ActionMailer::Base.deliveries.size", 1 do
      post organization_invitations_path(org), params: { email: invitado.email, role: "admin" }, as: :json, headers: auth_headers
    end
    assert_response :created

    email = ActionMailer::Base.deliveries.last
    raw_token = email.text_part.body.to_s[/\/invitations\/accept\?token=([^\s&]+)/, 1]
    assert_not_nil raw_token
    decoded_token = URI.decode_www_form_component(raw_token)

    post auth_login_path, params: { email: invitado.email, password: "TestPassword123!" }, as: :json
    assert_response :success
    @auth_token = response.parsed_body["access_token"]

    post accept_invitation_path(token: decoded_token), headers: auth_headers, as: :json
    assert_response :success
    assert_equal org.id, response.parsed_body["organization_id"]
    assert_equal "admin", response.parsed_body["role"]

    membership = org.memberships.find_by(user: invitado)
    assert_not_nil membership
    assert_equal "admin", membership.role
    assert_equal "active", membership.state
  end

  test "no envía correo si la creación de invitación falla por validación o permisos" do
    org = create(:organization)
    login_as_owner(org)

    assert_no_difference "ActionMailer::Base.deliveries.size" do
      post organization_invitations_path(org), params: { email: "badrole@ejemplo.com", role: "superadmin" }, as: :json, headers: auth_headers
    end
    assert_response :unprocessable_entity
    assert_equal "invalid_role", response.parsed_body["code"]

    post organization_invitations_path(org), params: { email: "dupmail@ejemplo.com", role: "member" }, as: :json, headers: auth_headers
    assert_response :created

    assert_no_difference "ActionMailer::Base.deliveries.size" do
      post organization_invitations_path(org), params: { email: "dupmail@ejemplo.com", role: "member" }, as: :json, headers: auth_headers
    end
    assert_response :unprocessable_entity
    assert_equal "invitation_already_pending", response.parsed_body["code"]
  end

  test "listar invitaciones pendientes soporta paginación con headers estándar" do
    org = create(:organization, plan: "pro")
    owner = login_as_owner(org)
    5.times do |i|
      create(:invitation, organization: org, email: "pag_inv_#{i}@ejemplo.com", role: "member", invited_by: owner)
    end

    get organization_invitations_path(org), params: { page: 2, per_page: 2 }, headers: auth_headers, as: :json
    assert_response :success

    json = response.parsed_body
    assert_kind_of Array, json
    assert_equal 2, json.size
    assert_equal "2", response.headers["X-Page"]
    assert_equal "2", response.headers["X-Per-Page"]
    assert_equal "5", response.headers["X-Total-Count"]
    assert_equal "3", response.headers["X-Total-Pages"]
  end

  test "crear invitación respeta max_members contando miembros activos e invitaciones pendientes sin enviar correo" do
    org = create(:organization, plan: "free")
    owner = login_as_owner(org)
    # 1 owner + 2 miembros activos + 2 invitaciones pendientes = 5 (límite del plan free)
    2.times do |i|
      create(:membership, user: create(:user, email: "seat_mem_#{i}@ejemplo.com"), organization: org, role: "member", state: "active")
    end
    2.times do |i|
      create(:invitation, organization: org, email: "seat_inv_#{i}@ejemplo.com", role: "member", invited_by: owner)
    end

    assert_no_difference ["Invitation.count", "ActionMailer::Base.deliveries.size"] do
      post organization_invitations_path(org), params: { email: "excedido@ejemplo.com", role: "member" }, as: :json, headers: auth_headers
    end

    assert_response :forbidden
    assert_equal "plan_limit_exceeded", response.parsed_body["code"]
  end
end
