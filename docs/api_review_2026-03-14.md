# Revisión API (Rails) — Errores, bugs, falencias, riesgos e inconsistencias

Fecha: 2026-03-14  
Alcance: revisión estática del código en `app/`, `config/` y rutas (`bin/rails routes`). No se ejecutaron tests.

## Resumen ejecutivo

La base implementa una plantilla SaaS multi-tenant (auth JWT, organizaciones, membresías/invitaciones, settings y módulo `projects`). Se detectaron **2 errores de sintaxis que rompen carga/ejecución**, varios bugs de autenticación/autorización, y riesgos de seguridad/consistencia propios de una API base.

**Verificación rápida realizada**
- `bin/rails routes`: OK (endpoints cargan).
- `ruby -c app/rodauth_app.rb`: **falla**.
- `ruby -c` sobre `app/**/*.rb` y `config/**/*.rb` (excepto el placeholder): **falla** en `app/controllers/auth/unlocks_controller.rb`.

---

## 1) Errores de sintaxis (bloqueantes)

### 1.1 `end` huérfano en placeholder
- **Evidencia:** `app/rodauth_app.rb:6` contiene `end` sin `class/module/def` abierto.
- **Impacto:** error de sintaxis al cargar el archivo (`SyntaxError: unexpected 'end'`).
- **Verificación:** `ruby -c app/rodauth_app.rb` falla.
- **Nota:** no hay referencias a `RodauthApp`/`rodauth_app` en el código (`rg` sin resultados); el archivo parece residuo de migración a JWT.
- **Corrección sugerida:** eliminar el `end` o convertir el archivo en módulo/clase válida.

### 1.2 Condición inválida en unlock de cuenta
- **Evidencia:** `app/controllers/auth/unlocks_controller.rb:11`
  ```ruby
  unless user && user.locked? && user.unlock_sent_at&.> (24.hours.ago)
  ```
- **Impacto:** `SyntaxError` al cargar el controller; el endpoint de unlock queda inutilizable.
- **Verificación:** `ruby -c app/controllers/auth/unlocks_controller.rb` falla.
- **Corrección sugerida:**
  ```ruby
  unless user && user.locked? && user.unlock_sent_at && user.unlock_sent_at > 24.hours.ago
  ```

---

## 2) Bugs funcionales

### 2.1 `Auth::UnlocksController` usa `audit_log!` sin definirlo
- **Evidencia:** llamada en `app/controllers/auth/unlocks_controller.rb:26-35`; no hay método `audit_log!` en ese controller.
- **Impacto:** al desbloquear con token válido se producirá `NoMethodError` (500) después de actualizar el usuario.
- **Contraste:** otros controllers auth definen `audit_log!` privado (`sessions_controller.rb`, `registrations_controller.rb`, `passwords_controller.rb`, `verifications_controller.rb`).

### 2.2 Doble render en autenticación JWT inválida/expirada
- **Evidencia:** `app/controllers/concerns/jwt_authenticatable.rb` renderiza en `decode_token` (401) y en membresía inválida (403) pero no detiene la cadena; `ApplicationController` ejecuta `before_action :require_authentication` después (`app/controllers/application_controller.rb:3-7,16-18`).
- **Impacto:** requests con token expirado/inválido o membresía inválida pueden disparar `AbstractController::DoubleRenderError`/500 en vez de una respuesta 401/403 limpia.
- **Corrección sugerida:** hacer que `authenticate_via_jwt` haga `return`/`throw :abort` tras renderizar, o que `require_authentication` no renderice si ya se hizo.

### 2.3 `OrganizationsController#destroy` puede borrar aunque no sea owner
- **Evidencia:** `app/controllers/organizations_controller.rb:34-40`
  ```ruby
  membership = ...
  render json: { error: "se requiere ser owner" }, status: :forbidden unless membership
  @organization.soft_delete!
  ```
- **Impacto:** si la condición falla, igual responde/continúa y ejecuta `soft_delete!` (además del riesgo de doble render por el `before_action ensure_owner`).
- **Corrección sugerida:** `return` tras el render o confiar solo en `before_action :ensure_owner`.

### 2.4 `MembershipsController#leave` no detiene ejecución cuando no hay membresía
- **Evidencia:** `app/controllers/organizations/memberships_controller.rb:44-56` renderiza `unless membership` pero no retorna; luego usa `membership.role`.
- **Impacto:** `NoMethodError` (500) si un usuario no miembro llama al endpoint.
- **Corrección sugerida:** agregar `return` después del render.

### 2.5 `MembershipsController#transfer_ownership` puede continuar en estados inválidos
- **Evidencia:** `app/controllers/organizations/memberships_controller.rb:58-67` renderiza cuando el nuevo owner no es admin activo pero solo hace `return unless new_owner_membership` (ok); sin embargo el flujo depende de renders previos y del estado cargado.
- **Impacto menor:** patrón frágil; fácil introducir doble render en cambios futuros.
- **Corrección sugerida:** usar retornos tempranos consistentes (`return render ...`).

### 2.6 Rate limit de login por IP no cubre emails inexistentes / no limpia en éxito
- **Evidencia:** `app/controllers/auth/sessions_controller.rb:10-18,79-108,33`.
- **Detalle:**
  - El contador en cache (`login_attempts:<ip>`) solo se incrementa dentro de `if user ...`; intentos con email inexistente no consumen intentos.
  - En login exitoso se resetean intentos del usuario (`reset_failed_attempts!`) pero **no** se limpia la key por IP en cache.
- **Impacto:** bypass parcial del rate-limit manual y posibilidad de bloquear una IP compartida tras éxitos.
- **Nota:** existe además Rack::Attack (`config/initializers/rack_attack.rb`) para `/auth/login`, lo que mitiga parcialmente, pero hay lógica duplicada/inconsistente.

### 2.7 Historial de contraseñas nunca se registra
- **Evidencia:** `User#password_not_recently_used` consulta `password_histories` (`app/models/user.rb:63-71`), pero no hay creación de `PasswordHistory` al registrar/cambiar/resetear contraseña (`PasswordsController` solo actualiza password).
- **Impacto:** la validación de “no reutilizar contraseña reciente” no puede funcionar efectivamente.
- **Corrección sugerida:** guardar el digest anterior en `PasswordHistory` antes/después de cambios de contraseña.

---

## 3) Riesgos de seguridad

### 3.1 Exposición de token de verificación en respuesta de registro
- **Evidencia:** `app/controllers/auth/registrations_controller.rb:49-54` devuelve `verification_token` en el JSON.
- **Impacto:** filtra un secreto de verificación por canal API/logs/cliente; cualquiera con esa respuesta puede verificar la cuenta.
- **Corrección sugerida:** no devolver el token; enviarlo solo por email.

### 3.2 Reset de contraseña no revoca refresh tokens/sesiones
- **Evidencia:** `app/controllers/auth/passwords_controller.rb:50-57` cambia contraseña pero no revoca `refresh_tokens`.
- **Impacto:** sesiones persistentes siguen válidas tras reset (riesgo si el reset fue por compromiso de cuenta).
- **Corrección sugerida:** revocar todos los refresh tokens activos del usuario al resetear/cambiar contraseña.

### 3.3 Flujo de email de verificación/reset/unlock probablemente inconsistente con rutas
- **Evidencia:**
  - Mailers generan URLs con query token a endpoints (`app/mailers/authentication_mailer.rb`, ej. `/auth/verify_email?token=...`).
  - Rutas exponen `POST /auth/verify_email`, `POST /auth/reset_password`, `POST /auth/unlock_account` (`config/routes.rb`).
- **Impacto:** un usuario que haga click en el enlace (GET) no completará la acción; además los controllers esperan `verification_token`/`reset_token`/`unlock_token` en params (no `token`).
- **Corrección sugerida:** alinear contrato (GET+redirect a frontend con token, o POST desde frontend) y nombres de parámetros.

### 3.4 Mensajes/errores revelan estado de cuenta
- **Evidencia:** `Auth::SessionsController` responde `Email verification required` (403) y `Account locked` (403) tras autenticar contraseña (`app/controllers/auth/sessions_controller.rb:22-30`).
- **Impacto:** permite enumerar estado de cuentas con credencial válida (o adivinar estados).
- **Corrección sugerida:** respuestas más genéricas cuando aplique; mantener detalle solo en logs internos.

### 3.5 Política de contraseña inconsistente entre registro y reset
- **Evidencia:** `User` valida complejidad/historial (`app/models/user.rb:47-71`), pero `PasswordsController#reset` solo valida longitud mínima (`app/controllers/auth/passwords_controller.rb:41-44`) y luego hace `update!`.
- **Impacto:** el reset puede aceptar contraseñas que no cumplen la política de complejidad (o fallar de forma inconsistente con 500 por validación).
- **Corrección sugerida:** usar la misma validación del modelo y devolver errores de validación uniformes.

---

## 4) Inconsistencias de diseño / mantenibilidad

### 4.1 Modelo de auth mezclado (JWT + sesión/cookies) en una API `api_only`
- **Evidencia:**
  - API declarada como `api_only` pero con cookies/sesión habilitadas (`config/application.rb:42-45`).
  - `JwtAuthenticatable` autentica por Bearer JWT (`app/controllers/concerns/jwt_authenticatable.rb`).
  - `ApplicationController` también lee sesión (`session[:user_id]`, `session[:organization_id]`) (`app/controllers/application_controller.rb:12-40`).
  - `OrganizationsController#switch` y `MembershipsController#leave` escriben/borran sesión (`organizations_controller.rb:48`, `memberships_controller.rb:53`).
- **Impacto:** comportamiento ambiguo (dos fuentes de verdad), bugs de contexto multi-tenant y superficie de seguridad mayor.
- **Recomendación:** definir una estrategia única. Para plantilla API JWT: eliminar dependencia de sesión y representar el “org actual” vía claim JWT / header explícito / endpoint de contexto.

### 4.2 Organización activa seleccionada “a la primera” de forma implícita
- **Evidencia:**
  - Login toma `user.memberships.active.first` (`sessions_controller.rb:36`, `143`).
  - `set_current_organization` toma la primera membresía activa si no hay sesión (`application_controller.rb:35-40`).
- **Impacto:** usuarios con múltiples organizaciones obtienen contexto no determinista; puede operar sobre la org equivocada.
- **Corrección sugerida:** requerir `organization_id` en login/switch o definir orden determinístico y explícito.

### 4.3 Auditoría inconsistente (dos mecanismos)
- **Evidencia:**
  - Existe `AuditLog.log!` + contexto por hilo (`app/models/audit_log.rb`).
  - Controllers auth implementan `audit_log!` local con firma/shape distinto y crean `AuditLog` directo; algunos campos difieren (`PasswordsController` incluye `action: "reset"` dentro de metadata y además usa `action` distinto).
  - `ApplicationController` setea `Thread.current[:audit_*]` manualmente en vez de `AuditLog.set_context/reset_context!`.
- **Impacto:** eventos difíciles de consultar de forma uniforme; mayor riesgo de bugs (como 2.1).
- **Corrección sugerida:** unificar en un helper único (`AuditLog.log!` o concern) con contrato de metadata estable.

### 4.4 Uso de `Current.organization` mezclado con `@organization`/params
- **Evidencia:** `ProjectsController#index` busca la org del usuario por `Current.organization.id` (`app/controllers/projects_controller.rb:8`); `SettingsController` opera sobre `Current.organization` aunque cargó `@organization` por parámetro (`app/controllers/organizations/settings_controller.rb:9-25,56-75`).
- **Impacto:** rutas con `organization_id` pueden ignorar el parámetro o comportarse distinto según el contexto JWT/sesión.
- **Corrección sugerida:** usar consistentemente la organización autorizada proveniente del path (y validar pertenencia) o un contexto único bien definido.

### 4.5 Controladores con `render` sin `return` (patrón frágil)
- **Evidencia:** múltiples casos (`organizations_controller.rb:36,58,63,68`, `projects_controller.rb:42,47,52`, `memberships_controller.rb:45,61,65,93,98,103`, `invitations_controller.rb:100,105,110,115`, `settings_controller.rb:58,63,68,73`).
- **Impacto:** riesgo de doble render o ejecución posterior no deseada (ya materializado en 2.3 y 2.4).
- **Corrección sugerida:** convención `return render ...` en guards.

### 4.6 `ProjectsController` no aplica el scope `not_deleted` en `show/update/destroy`
- **Evidencia:** `set_project` usa `Current.organization.projects.find_by(id: params[:id])` (`app/controllers/projects_controller.rb:41-44`); `index` sí filtra `not_deleted`.
- **Impacto:** proyectos soft-deleted pueden seguir siendo consultados/modificados.
- **Corrección sugerida:** usar `not_deleted` (o `active/not_deleted` según regla) en el finder.

### 4.7 Configuración/rate-limit con piezas muertas o desalineadas
- **Evidencia:**
  - `Rack::Attack` limita `PATCH /auth/password` y `POST .../invitations` por `req.env["current_user"]` (`config/initializers/rack_attack.rb:22-30`), pero la app no setea `req.env["current_user"]` y no existe ruta `PATCH /auth/password`.
  - El subscriber de Rack::Attack también depende de `req.env["current_user"]`.
- **Impacto:** throttling/auditoría “por usuario” no funciona como se espera.
- **Corrección sugerida:** setear `request.env["current_user"]` al autenticar o usar otro discriminador (user id del JWT); alinear rutas.

### 4.8 Respuestas/contratos no uniformes
- **Evidencia:** mezcla de `{error: ...}`, `{errors: [...]}`, `{message: ...}`; `logout` devuelve `204` sin body; `register` devuelve token sensible; `refresh` devuelve token plano.
- **Impacto:** cliente más complejo y propenso a errores.
- **Corrección sugerida:** definir contrato JSON uniforme (códigos/shape de error y éxito).

### 4.9 Hallazgos menores de código
- `app/controllers/organizations/settings_controller.rb` declara `private` dos veces y contiene métodos privados duplicados en estructura.
- `app/controllers/organizations_controller.rb#destroy` chequea owner dos veces (before_action + manual) y de forma insegura.
- `app/models/refresh_token.rb` define defaults en `before_validation` y también en `create_for_user` (redundante, no crítico).
- `Invitation` valida presencia de token pero también lo genera en `before_validation` (ok, pero redundante).
- `PasswordHistory` no tiene validaciones (solo relación).
- No se observaron tests para estos flujos en la revisión rápida (solo se confirmó carga de rutas/sintaxis).

---

## 5) Prioridad recomendada de corrección

1. **Bloqueantes (ahora):** 1.1, 1.2, 2.1, 2.2, 2.3, 2.4.
2. **Seguridad alta:** 3.1, 3.2, 3.5, 2.6.
3. **Consistencia de producto/API:** 4.1, 4.2, 3.3, 4.3, 4.6.
4. **Hardening/mantenibilidad:** 4.5, 4.7, 4.8, 4.9.

## 6) Nota sobre el estado “plantilla SaaS”

Como base reutilizable está bien encaminada (módulos de auth/org/memberships/settings/projects). Para considerarla plantilla confiable, conviene cerrar primero el modelo de autenticación (JWT-only o sesión), unificar auditoría/errores y agregar pruebas de integración para: login/refresh/lockout/unlock/reset, aislamiento por organización y permisos por rol.
