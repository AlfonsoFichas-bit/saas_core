# Seguimiento de revisión API (Rails)

Fecha: 2026-03-15  
Base comparada: `docs/api_review_2026-03-14.md`  
Alcance: revisión estática del estado actual del código (`app/`, `config/`, rutas). No se ejecutaron tests.

## Verificación realizada

- `ruby -c app/controllers/concerns/jwt_authenticatable.rb app/controllers/application_controller.rb app/controllers/auth/sessions_controller.rb app/controllers/auth/registrations_controller.rb app/controllers/auth/passwords_controller.rb app/controllers/auth/verifications_controller.rb app/controllers/auth/unlocks_controller.rb app/controllers/organizations_controller.rb app/controllers/organizations/memberships_controller.rb app/controllers/organizations/invitations_controller.rb app/controllers/organizations/settings_controller.rb app/controllers/projects_controller.rb app/models/user.rb app/models/membership.rb app/models/invitation.rb app/models/organization_setting.rb app/models/refresh_token.rb config/routes.rb config/initializers/rack_attack.rb config/application.rb`: **OK**.
- `app/rodauth_app.rb` (placeholder roto reportado antes): **ya no existe**.
- No se encontraron usos de `audit_log!` local ni de `session[...]` en controllers/config auth (`rg` sin resultados).

## Resumen

La mayoría de los hallazgos bloqueantes y de seguridad alta del documento original fueron corregidos. La base quedó más consistente como plantilla API JWT multi-tenant. Persisten algunos riesgos/decisiones de diseño (no bloqueantes de sintaxis) que conviene cerrar antes de usarla como plantilla final.

## Hallazgos del 2026-03-14: estado

### 1) Errores de sintaxis (bloqueantes)

- **1.1 `end` huérfano en `app/rodauth_app.rb` — RESUELTO.** El archivo ya no existe.
- **1.2 Condición inválida en unlock — RESUELTO.** `Auth::UnlocksController` usa una condición válida con expiración de 24h y retorna temprano en token inválido/expirado (`app/controllers/auth/unlocks_controller.rb`).

### 2) Bugs funcionales

- **2.1 `audit_log!` faltante en unlock — RESUELTO.** Se usa `AuditLog.log!` (`app/controllers/auth/unlocks_controller.rb`).
- **2.2 Doble render en JWT inválida/expirada — RESUELTO.** `JwtAuthenticatable` renderiza y retorna; `ApplicationController#require_authentication` evita render si ya se respondió (`app/controllers/concerns/jwt_authenticatable.rb`, `app/controllers/application_controller.rb`).
- **2.3 `OrganizationsController#destroy` borraba sin owner — RESUELTO.** Se separaron guards (`ensure_membership`, `ensure_owner`) y `destroy` solo ejecuta `soft_delete!` tras pasar filtros (`app/controllers/organizations_controller.rb`).
- **2.4 `MembershipsController#leave` sin `return` — RESUELTO.** Guards con retorno temprano; usa `@current_membership` cargado por `ensure_membership_in_org` (`app/controllers/organizations/memberships_controller.rb`).
- **2.5 `transfer_ownership` flujo frágil — RESUELTO (mejorado).** Validaciones con retornos tempranos y transacción para el cambio de roles (`app/controllers/organizations/memberships_controller.rb`).
- **2.6 Rate limit de login inconsistente — RESUELTO (enfoque simplificado).** Se eliminó la lógica manual por IP en `SessionsController`; el límite queda en Rack::Attack (`app/controllers/auth/sessions_controller.rb`, `config/initializers/rack_attack.rb`).
- **2.7 Historial de contraseñas nunca se registra — RESUELTO.** `User` registra historial en `after_save :record_password_history` y valida reutilización reciente (`app/models/user.rb`).

### 3) Riesgos de seguridad

- **3.1 Exposición de token de verificación en registro — RESUELTO.** El registro responde solo mensaje/id/email; el token se envía por mail (`app/controllers/auth/registrations_controller.rb`).
- **3.2 Reset sin revocar refresh tokens — RESUELTO.** Tanto reset como cambio de contraseña revocan refresh tokens activos (`app/controllers/auth/passwords_controller.rb`, `app/models/user.rb#revoke_all_refresh_tokens!`).
- **3.3 Flujo de email/token desalineado — RESUELTO (contrato alineado).** Mailers enlazan al frontend con `verification_token/reset_token/unlock_token`; controllers aceptan esos params (o `token`) (`app/mailers/authentication_mailer.rb`, controllers auth).
- **3.4 Mensajes revelan estado de cuenta — PARCIAL.** Login/refresh siguen devolviendo `Account locked` / `Email verification required` (`app/controllers/auth/sessions_controller.rb`).
- **3.5 Política de contraseña inconsistente en reset — RESUELTO.** Reset/update asignan atributos y usan `save`/validaciones del modelo; errores de validación se devuelven de forma uniforme (`app/controllers/auth/passwords_controller.rb`, `app/models/user.rb`).

### 4) Inconsistencias de diseño / mantenibilidad

- **4.1 Auth mezclada JWT + sesión/cookies — RESUELTO.** No se usa sesión para auth/contexto; `config/application.rb` mantiene API-only sin cookie/session store. `switch` emite un nuevo access token con `org` (`app/controllers/organizations_controller.rb`).
- **4.2 Organización activa implícita — PARCIAL.** Si no se pasa `organization_id`, se toma la primera membresía activa por `created_at` (determinístico), pero sigue siendo selección implícita (`JwtAuthenticatable`, `Auth::SessionsController#resolve_membership`).
- **4.3 Auditoría inconsistente — RESUELTO.** Se unificó en `AuditLog.log!` y contexto con `AuditLog.set_context/reset_context!` (`app/controllers/application_controller.rb`, `app/models/audit_log.rb`).
- **4.4 Uso mixto de `Current.organization` vs `@organization` — RESUELTO.** `ProjectsController` y `SettingsController` operan sobre la organización del contexto/params cargada y autorizada; settings usa `@organization` (`app/controllers/projects_controller.rb`, `app/controllers/organizations/settings_controller.rb`).
- **4.5 `render` sin `return` — RESUELTO en los casos críticos revisados.** Los guards revisados usan retorno temprano.
- **4.6 Projects soft-deleted visibles fuera de index — RESUELTO.** `set_project` usa `not_deleted` (`app/controllers/projects_controller.rb`).
- **4.7 Rack::Attack desalineado — RESUELTO.** Reglas alineadas a rutas reales (`/auth/password` PATCH, invitations por org), límites por usuario extraídos del JWT, y auditoría de throttle resuelve usuario por JWT (`config/initializers/rack_attack.rb`).
- **4.8 Contratos JSON no uniformes — PARCIAL.** Existen `render_error`/`render_validation_errors`, pero aún hay respuestas manuales `{error: ...}` en varios controllers.
- **4.9 Hallazgos menores — PARCIAL.**
  - Corregido: settings ya no tiene estructura `private` duplicada y unifica serialización/secret masking.
  - Corregido: `PasswordHistory` ahora se usa efectivamente.
  - Pendiente menor: `Invitation` genera token en `before_validation` y `before_create` (redundante).
  - Pendiente menor: naming/env de rate limit para reset (`RATE_LIMIT_FORGOT_PASSWORD_PER_HOUR` usado también para reset).

## Mejoras adicionales observadas (no estaban en el original)

- Tokens sensibles hasheados en DB (verificación/reset/unlock de usuario e invitaciones) en vez de almacenarse en texto plano (`app/models/user.rb`, `app/models/invitation.rb`).
- Aceptación de invitación valida que el email autenticado coincida con la invitación y reactivación controlada de membresía suspendida (`app/controllers/organizations/invitations_controller.rb`).
- Settings sensibles (`webhooks_secret`) se enmascaran para no-admin y se filtran en auditoría (`app/models/organization_setting.rb`, `app/controllers/organizations/settings_controller.rb`).
- Endpoint `PATCH /auth/password` para cambio autenticado de contraseña con revocación de refresh tokens (`config/routes.rb`, `app/controllers/auth/passwords_controller.rb`).
- JWT incluye `jti`; refresh token se revoca y rota en transacción.

## Pendientes recomendados (siguiente pasada)

1. **Definir política de mensajes de auth**: decidir si `login/refresh` deben ser genéricos para no revelar estado de cuenta (3.4).
2. **Uniformar contrato de errores**: usar `render_error`/`render_validation_errors` en todos los controllers (`code`, `error`, `errors`).
3. **Hacer explícita la selección de organización**: requerir `organization_id` (o header) cuando el usuario pertenezca a múltiples organizaciones; documentar el comportamiento por defecto.
4. **Agregar tests de integración/request** (mínimo): login/refresh/logout, lockout+unlock, reset/change password (revoca refresh tokens), verificación email, aislamiento por organización, permisos por rol, aceptación de invitación por email correcto/incorrecto.
5. **Limpieza menor**: quitar generación duplicada de token en `Invitation`; separar env de rate limit para reset si se desea configurarlo independientemente.

## Conclusión

El estado actual **sí soluciona los problemas bloqueantes reportados** y cubre la mayor parte de los bugs/riesgos importantes del documento original. Para considerarlo “plantilla SaaS base lista para reutilizar”, faltan principalmente decisiones de contrato (errores/mensajes/selección de org) y cobertura de tests automatizados.
