# Propuesta de mejoras para la plantilla API SaaS (Rails)

Fecha: 2026-12-16  
Referencia: `docs/goal-and-requirements.md` y `docs/api_review_2026-03-14_followup.md`  
Estado: **Completado (Fases 1, 2 y 3 implementadas)**

## Objetivo

Consolidar los elementos que faltan para convertir el repositorio en una plantilla SaaS multi-tenant lista para reutilizar en producción, manteniendo el foco 100% en **Ruby on Rails API-only**, sin sobreingeniería y respetando el contrato uniforme de errores (`error`, `code`, `errors`).

---

## 1. Envío de email en invitaciones (`InvitationMailer`) — IMPLEMENTADO

### Problema actual
`Organizations::InvitationsController#create` genera correctamente un `raw_token` y almacena su digest SHA-256 en la tabla `invitations`, pero:
- No expone `raw_token` en la respuesta JSON (correcto por seguridad).
- No envía ningún correo electrónico al destinatario.

En consecuencia, el flujo de invitación no puede completarse de extremo a extremo fuera de tests.

### Diseño propuesto
- Crear `app/mailers/invitation_mailer.rb` con acción `invite(invitation:, raw_token:)`:
  - Destinatario: `invitation.email`.
  - Remitente: `RodauthConfig::DEFAULT_FROM_EMAIL`.
  - Asunto: `"Te han invitado a unirte a #{invitation.organization.name}"`.
  - Enlace al frontend: `#{FRONTEND_URL}/invitations/accept?token=#{ERB::Util.url_encode(raw_token)}`.
  - Plantillas HTML y texto plano (`app/views/invitation_mailer/invite.html.erb` y `.text.erb`) indicando organización, rol asignado, quién invitó y fecha de expiración (72h).
- En `Organizations::InvitationsController#create`, despachar `InvitationMailer.invite(invitation: invitation, raw_token: invitation.raw_token).deliver_later` tras crear la invitación.

### Consideraciones de seguridad
- Nunca registrar ni devolver `raw_token` en respuestas JSON ni en `AuditLog`.
- Mantener la validación actual en `accept` (email autenticado debe coincidir con `invitation.email`, invitación no expirada ni aceptada y organización activa).

### Archivos previstos
- `app/mailers/invitation_mailer.rb`
- `app/views/invitation_mailer/invite.html.erb`
- `app/views/invitation_mailer/invite.text.erb`
- `app/controllers/organizations/invitations_controller.rb`
- `test/mailers/invitation_mailer_test.rb`
- `test/requests/invitations_test.rb`

---

## 2. Ejecución automática de tests en CI — IMPLEMENTADO

### Problema actual
`.github/workflows/ci.yml` ejecuta `bin/brakeman`, `bin/bundler-audit` y `bin/rubocop`, pero **no tiene un job que ejecute `bin/rails test`**. Un PR puede romper pruebas funcionales o de seguridad y pasar CI en verde.

### Diseño propuesto
- Agregar un job `test` en `.github/workflows/ci.yml`:
  - `uses: actions/checkout@v6`
  - `uses: ruby/setup-ruby@v1` con `bundler-cache: true`
  - Variables mínimas de entorno (`RAILS_ENV: test`, `CI: true`)
  - Comando: `bin/rails db:test:prepare && bin/rails test`

### Archivos previstos
- `.github/workflows/ci.yml`

---

## 3. RBAC centralizado por permisos — IMPLEMENTADO

### Problema actual
`docs/goal-and-requirements.md` define como capacidad central tener un único punto de autorización por permiso (`projects:create`, `settings:write`, etc.). Actualmente los checks de rol (`ensure_owner_or_admin`, `ensure_owner`, `ensure_admin_or_owner`) están duplicados en cada controlador.

### Diseño propuesto
- Definir una matriz centralizada de permisos (por ejemplo `app/models/permissions.rb` o `app/services/rbac/permissions.rb`) con permisos granulares por dominio:
  - **Organizaciones**: `organizations:read`, `organizations:update`, `organizations:delete`
  - **Membresías**: `memberships:read`, `memberships:manage`, `memberships:transfer_ownership`
  - **Invitaciones**: `invitations:read`, `invitations:create`, `invitations:revoke`
  - **Configuración**: `settings:read`, `settings:read_secrets`, `settings:write`
  - **Proyectos**: `projects:read`, `projects:create`, `projects:update`, `projects:delete`
  - **Auditoría**: `audit_logs:read`
- Matriz inicial por rol:
  - `owner`: todos los permisos (`*`).
  - `admin`: todos excepto `organizations:delete` y `memberships:transfer_ownership` (manteniendo reglas de jerarquía en `Membership#can_manage?` y `#can_assign_role?`).
  - `member`: `organizations:read`, `memberships:read`, `settings:read`, `projects:read`.
  - `viewer`: `organizations:read`, `memberships:read`, `settings:read`, `projects:read`.
- Exponer `Membership#can?(permission)` y `Membership#permissions`.
- Agregar un helper `authorize!(permission, membership: @current_membership)` en `ApplicationController` que devuelva `403 Forbidden` con contrato uniforme (`code: "forbidden"` o código específico) si falta el permiso.
- Migrar gradualmente los controladores para usar `authorize!` manteniendo compatibilidad con códigos de error y tests existentes.

### Archivos previstos
- `app/models/permissions.rb` (o `app/models/concerns/rbac_permissions.rb`)
- `app/models/membership.rb`
- `app/controllers/application_controller.rb`
- Controladores de dominio (`organizations`, `memberships`, `invitations`, `settings`, `projects`)
- `test/models/membership_test.rb`

---

## 4. Endpoints clave y manejo global de errores — IMPLEMENTADO

### 4.1 `GET /auth/me`
Permite a cualquier cliente/frontend hidratar la sesión al arrancar sin encadenar múltiples llamadas.

- **Autenticación**: Bearer JWT requerido (no requiere organización activa).
- **Respuesta `200 OK`**:
  ```json
  {
    "user": {
      "id": 1,
      "email": "usuario@ejemplo.com",
      "email_verified": true
    },
    "active_organization": {
      "id": 10,
      "name": "Acme",
      "slug": "acme",
      "role": "owner",
      "permissions": ["organizations:read", "projects:create", "..."]
    },
    "organizations_count": 2,
    "organization_selection_required": false
  }
  ```
  *(Si `Current.organization` es `nil`, `active_organization` es `null` y `organization_selection_required` es `true` cuando `organizations_count > 1`.)*

### 4.2 `GET /organizations/:organization_id/audit_logs`
Permite a `owner` y `admin` consultar los eventos de auditoría de su organización (aislados estrictamente por `organization_id`).

- **Autorización**: requiere membresía activa en `@organization` y permiso `audit_logs:read` (`owner`/`admin`).
- **Filtros opcionales por query string**:
  - `action` (ej. `login`, `cambiar_rol`, `soft_delete`)
  - `actor_id`
  - `from` / `to` (ISO-8601)
  - `page` y `per_page` (ver sección 5)
- **Orden**: `created_at DESC, id DESC`.
- **Seguridad**: nunca expone registros de otras organizaciones ni sin `organization_id`.

### 4.3 `rescue_from` global en `ApplicationController`
Garantiza que los errores de entrada o de framework siempre respondan en JSON con el contrato `{ error, code }`:
- `ActionDispatch::Http::Parameters::ParseError` → `400 Bad Request` (`code: "invalid_json"`)
- `ActionController::ParameterMissing` → `422 Unprocessable Entity` (`code: "parameter_missing"`)
- `ActiveRecord::RecordNotFound` → `404 Not Found` (`code: "not_found"`)

### Archivos previstos
- `config/routes.rb`
- `app/controllers/application_controller.rb`
- `app/controllers/auth/sessions_controller.rb` (o `app/controllers/auth/me_controller.rb`)
- `app/controllers/organizations/audit_logs_controller.rb`
- `test/requests/auth_me_test.rb`
- `test/requests/organization_audit_logs_test.rb`

---

## 5. Paginación estándar e interfaz base de planes (`entitlements`) — IMPLEMENTADO

### 5.1 Paginación reutilizable (sin dependencias externas obligatorias)
- Concern `app/controllers/concerns/paginatable.rb`:
  - Parámetros: `page` (default `1`, mínimo `1`) y `per_page` (default `25`, máximo `100`).
  - Modo compatible hacia atrás para no romper clientes actuales:
    - Paginación con envelope `{ data, meta }` y headers en `GET /organizations/:id/audit_logs`, y headers estándar (`X-Page`, `X-Per-Page`, `X-Total-Count`, `X-Total-Pages`) manteniendo arrays JSON en `GET /projects`, `GET /organizations/:id/memberships` y `GET /organizations/:id/invitations`.

### 5.2 Capa base de planes y cuotas por organización
Alineado con `docs/goal-and-requirements.md` (*"dejar una interfaz de `plan` / `entitlements` lista en la organización sin construir billing complejo"*):
- Columna `plan` en `organizations` (default `"free"`, índice, valores `%w[free pro enterprise]`), protegida contra `mass-assignment` en endpoints públicos.
- Catálogo declarativo de límites por plan en `Organization::PLANS`:
  - `max_members`, `max_projects`, `audit_logs_retention_days`, `webhooks_enabled`.
- Métodos en `Organization`:
  - `plan_limits`, `limit_for(resource)`, `entitlement?(feature)`, `within_limit?(resource, current_count)` y `occupied_seats_count`.
- Validación de cuotas en creación de proyectos (`max_projects`), creación de invitaciones y reactivación de membresías suspendidas (`max_members`), devolviendo `403 Forbidden` con `code: "plan_limit_exceeded"`.

### Archivos implementados
- `app/controllers/concerns/paginatable.rb`
- `db/migrate/20261216000001_add_plan_to_organizations.rb`
- `db/schema.rb`
- `app/models/organization.rb`
- `app/controllers/organizations_controller.rb`
- `app/controllers/auth/me_controller.rb`
- `app/controllers/projects_controller.rb`
- `app/controllers/organizations/memberships_controller.rb`
- `app/controllers/organizations/invitations_controller.rb`
- `test/models/organization_test.rb`
- `test/requests/organizations_test.rb`
- `test/requests/projects_test.rb`
- `test/requests/memberships_test.rb`
- `test/requests/invitations_test.rb`
- `test/requests/auth_me_test.rb`
- `test/requests/rate_limiting_test.rb`

---

## Orden recomendado de implementación

1. **Fase 1 (Crítico / cierres de hueco):**
   - Ítem 1 (`InvitationMailer`)
   - Ítem 2 (Job `test` en `.github/workflows/ci.yml`)
   - Ítem 4.3 (`rescue_from` global en `ApplicationController`)
2. **Fase 2 (Núcleo SaaS reutilizable):**
   - Ítem 3 (RBAC centralizado con matriz de permisos)
   - Ítem 4.1 (`GET /auth/me`)
   - Ítem 4.2 (`GET /organizations/:id/audit_logs` con `Paginatable`)
3. **Fase 3 (Extensibilidad de negocio):**
   - Ítem 5.1 (headers de paginación en listados existentes)
   - Ítem 5.2 (interfaz base de `plan` y `entitlements` en `Organization`)

---

## Criterios de aceptación

- Todos los nuevos endpoints y errores cumplen el contrato `{ error, code, errors }`.
- Todas las rutas nuevas tienen tests de integración cubriendo éxito, aislamiento multi-tenant y permisos por rol.
- `bin/rails test`, `bin/rubocop`, `bin/brakeman` y `bin/bundler-audit` pasan sin errores en CI.
- `README.md` y `.env.example` quedan actualizados con los nuevos endpoints y variables si aplica.
