# SaaS Multi-tenant Base

Plantilla base SaaS multi-inquilino con Ruby on Rails API mode, autenticación JWT, aislamiento por organización y RBAC.

## Stack

- Ruby on Rails 8.1 (API mode)
- SQLite (desarrollo) / PostgreSQL (producción)
- JWT para autenticación
- Rack::Attack para rate limiting
- Row-Level Security (PostgreSQL) para aislamiento de datos

## Inicio rápido

### 1. Instalar dependencias

```bash
bundle install
```

### 2. Configurar variables de entorno

Copia el archivo de ejemplo y edita los valores:

```bash
cp .env.example .env
```

Edita `.env` con tus valores:

```env
JWT_SECRET_KEY=tu-clave-secreta-al menos-256-bits
JWT_ACCESS_TOKEN_TTL=15m
JWT_REFRESH_TOKEN_TTL=30d
RATE_LIMIT_LOGIN_PER_MINUTE=5
RATE_LIMIT_REGISTER_PER_HOUR=3
PASSWORD_MIN_LENGTH=12
DEFAULT_FROM_EMAIL=tu-email@dominio.com
SMTP_USERNAME=tu-usuario-smtp
SMTP_PASSWORD=tu-password-smtp
SMTP_ADDRESS=smtp.tu-proveedor.com
SMTP_PORT=587
```

### 3. Crear la base de datos

```bash
rails db:create
rails db:migrate
rails db:seed
```

### 4. Iniciar el servidor

```bash
rails server
```

La API estará disponible en `http://localhost:3000`.

## Autenticación (JWT)

La API utiliza autenticación basada en JWT (JSON Web Tokens). No hay sesiones de cookie para la API.

### Flujo de autenticación

1. **Registro**: `POST /auth/register`
   ```json
   POST /auth/register
   { "email": "usuario@ejemplo.com", "password": "TestPassword123!" }
   ```
   Respuesta: 201 Created con `user_id`, `email`, y `verification_token`.

2. **Verificar email**: `POST /auth/verify_email`
   ```json
   POST /auth/verify_email
   { "verification_token": "token-del-email" }
   ```

3. **Login**: `POST /auth/login`
   ```json
   POST /auth/login
   { "email": "usuario@ejemplo.com", "password": "TestPassword123!" }
   ```
   Respuesta: 200 OK con `access_token`, `refresh_token`, `expires_in`.

4. **Usar el token**: Incluye el token en el header de todas las peticiones autenticadas:
   ```
   Authorization: Bearer <access_token>
   ```

5. **Refrescar token**: `POST /auth/refresh`
   ```json
   POST /auth/refresh
   { "refresh_token": "refresh-token-del-login" }
   ```

6. **Logout**: `DELETE /auth/logout`
   ```json
   DELETE /auth/logout
   { "refresh_token": "refresh-token-a-revocar" }
   ```

### Ejemplo con curl

```bash
# Registrar usuario
curl -X POST http://localhost:3000/auth/register \
  -H "Content-Type: application/json" \
  -d '{"email":"usuario@ejemplo.com","password":"TestPassword123!"}'

# Verificar email (usar el token del email de verificación)
curl -X POST http://localhost:3000/auth/verify_email \
  -H "Content-Type: application/json" \
  -d '{"verification_token":"token-del-email"}'

# Login
curl -X POST http://localhost:3000/auth/login \
  -H "Content-Type: application/json" \
  -d '{"email":"usuario@ejemplo.com","password":"TestPassword123!"}'
  # Respuesta: {"access_token":"...","refresh_token":"...","expires_in":900}

# Acceder a endpoint protegido
curl -X GET http://localhost:3000/organizations \
  -H "Authorization: Bearer <access_token>"
```

## Roles y permisos

| Rol | Puede crear org | Puede editar org | Puede eliminar org | Puede crear proyectos | Puede editar proyectos | Puede eliminar proyectos |
|-----|-----------------|------------------|--------------------|-----------------------|------------------------|--------------------------|
| owner | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| admin | ❌ | ✅ | ❌ | ✅ | ✅ | ❌ |
| member | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ |
| viewer | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ |

## Endpoints de autenticación

| Método | Endpoint | Descripción | Autenticación |
|--------|----------|-------------|---------------|
| POST | /auth/register | Registrar usuario | No |
| POST | /auth/login | Iniciar sesión | No |
| DELETE | /auth/logout | Cerrar sesión (revocar refresh token) | Sí (Bearer) |
| POST | /auth/refresh | Refrescar access token | No |
| POST | /auth/forgot_password | Solicitar reset de contraseña | No |
| POST | /auth/reset_password | Restablecer contraseña con token | No |
| POST | /auth/verify_email | Verificar email con token | No |
| POST | /auth/resend_verification | Reenviar email de verificación | No |
| POST | /auth/unlock_account | Desbloquear cuenta con token | No |

## Endpoints de organizaciones

| Método | Endpoint | Descripción | Rol requerido |
|--------|----------|-------------|---------------|
| GET | /organizations | Listar organizaciones del usuario | Cualquier miembro |
| POST | /organizations | Crear organización | owner/admin |
| GET | /organizations/:id | Detalle de organización | Cualquier miembro |
| PATCH | /organizations/:id | Actualizar organización | owner/admin |
| DELETE | /organizations/:id | Soft delete de organización | owner |
| POST | /organizations/:id/switch | Cambiar organización activa | Cualquier miembro |

## Endpoints de proyectos

| Método | Endpoint | Descripción | Rol requerido |
|--------|----------|-------------|---------------|
| GET | /projects | Listar proyectos de la org activa | Cualquier miembro |
| POST | /projects | Crear proyecto | owner/admin |
| GET | /projects/:id | Detalle de proyecto | Cualquier miembro |
| PATCH | /projects/:id | Actualizar proyecto | owner/admin |
| DELETE | /projects/:id | Soft delete de proyecto | owner/admin |

## Endpoints de configuración por organización

| Método | Endpoint | Descripción | Rol requerido |
|--------|----------|-------------|---------------|
| GET | /organizations/:id/settings | Listar configuraciones | Cualquier miembro |
| GET | /organizations/:id/settings/:key | Detalle de un setting | Cualquier miembro |
| PATCH | /organizations/:id/settings/:key | Actualizar un setting | owner/admin |
| POST | /organizations/:id/settings/:key/reset | Resetear a valor por defecto | owner/admin |

## Seguridad

- **Aislamiento de datos**: Todos los recursos están aislados por `organization_id`. Un usuario no puede acceder a recursos de otra organización.
- **Rate limiting**: Los endpoints de autenticación tienen límites estrictos por IP. Los endpoints autenticados tienen límites por usuario.
- **Auditoría**: Todas las mutaciones importantes (login, logout, cambio de rol, creación de organización, etc.) se registran en `audit_logs`.
- **Contraseñas**: Mínimo 12 caracteres, requiere mayúscula, minúscula, número y caracter especial. No se permiten contraseñas comprometidas (HaveIBeenPwned) ni reutilizar las últimas 5.
- **Auditoría de seguridad**: Se registran eventos como `failed_login`, `account_locked`, `password_changed`, `password_reset_completed`, `email_verified`, `email_changed`, `token_revoked`, `rate_limit_exceeded`.

## Testing

```bash
# Ejecutar todos los tests
rails test

# Ejecutar un archivo de prueba específico
rails test test/requests/auth_security_test.rb
```

## Despliegue

La aplicación está preparada para desplegarse con Kamal (incluido en el Gemfile). Configura las variables de entorno en producción:

- `JWT_SECRET_KEY`: Clave secreta para firmar JWT (mínimo 256 bits)
- `JWT_ACCESS_TOKEN_TTL`: Tiempo de vida del access token (default: 15 minutos)
- `JWT_REFRESH_TOKEN_TTL`: Tiempo de vida del refresh token (default: 30 días)
- `SMTP_USERNAME`, `SMTP_PASSWORD`, `SMTP_ADDRESS`, `SMTP_PORT`: Para envío de emails
- `DEFAULT_FROM_EMAIL`: Email remitente
- `APP_HOST`: Host de la aplicación en producción

## Arquitectura

```
├── app/
│   ├── controllers/
│   │   ├── auth/
│   │   │   ├── sessions_controller.rb    # Login, refresh, logout
│   │   │   ├── registrations_controller.rb # Registro
│   │   │   ├── passwords_controller.rb   # Reset de contraseña
│   │   │   ├── verifications_controller.rb # Verificación de email
│   │   │   └── unlocks_controller.rb     # Desbloqueo de cuenta
│   │   ├── organizations_controller.rb
│   │   ├── organizations/
│   │   │   ├── memberships_controller.rb
│   │   │   ├── invitations_controller.rb
│   │   │   └── settings_controller.rb
│   │   ├── projects_controller.rb
│   │   └── application_controller.rb     # JWT authentication
│   ├── models/
│   │   ├── user.rb
│   │   ├── organization.rb
│   │   ├── membership.rb
│   │   ├── invitation.rb
│   │   ├── project.rb
│   │   ├── organization_setting.rb
│   │   ├── audit_log.rb
│   │   ├── refresh_token.rb
│   │   └── password_history.rb
│   ├── mailers/
│   │   └── authentication_mailer.rb
│   └── controllers/concerns/
│       └── jwt_authenticatable.rb
├── config/
│   ├── initializers/
│   │   ├── rack_attack.rb       # Rate limiting
│   │   └── rodauth.rb           # Configuración de JWT
│   ├── routes.rb
│   └── environments/
├── db/
│   └── migrate/
└── test/
    ├── models/
    └── requests/
```

## Licencia

MIT