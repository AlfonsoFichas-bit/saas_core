# Tasks

## 1. Dependencies & Configuration

- [x] 1.1 Add `rodauth`, `rodauth-rails`, `pwned`, `rack-attack`, `jwt` to Gemfile and run `bundle install`
  - **Verify:** `bundle check` passes; gems appear in `bundle list`

- [x] 1.2 Create Rodauth initializer (`config/initializers/rodauth.rb`) with core configuration
  - **Verify:** Rails console loads without errors; `Rodauth::OpenAPI` generates schema

- [x] 1.3 Create Rack::Attack initializer (`config/initializers/rack_attack.rb`) with throttle rules from design
  - **Verify:** Rails console loads; `Rack::Attack.cache` configured

- [x] 1.4 Add environment variable documentation to `.env.example` and `config/application.rb`
  - **Verify:** `.env.example` contains all variables from design; Rails loads without missing key errors
## 2. Database Migrations

- [x] 2.1 Generate migration for `refresh_tokens` table (per design schema)
  - **Verify:** `rails db:migrate` creates table with indexes; `rails db:rollback` works

- [x] 2.2 Generate migration for User columns: `email_verified`, `email_verification_token`, `email_verification_sent_at`, `password_reset_token`, `password_reset_sent_at`, `failed_login_attempts`, `locked_at`, `unlock_token`, `unlock_sent_at`, `last_password_change_at`
  - **Verify:** Migration runs; `User.new` has all attributes

- [x] 2.3 Generate migration for `password_histories` table with index
  - **Verify:** Migration runs; `PasswordHistory` model associates with User

- [x] 2.4 Run migrations in development and test; verify schema matches design
  - **Verify:** `rails db:migrate RAILS_ENV=development` and `RAILS_ENV=test` succeed; `rails db:schema:dump` matches

## 3. Rodauth Configuration

- [x] 3.1 Enable Rodauth features in initializer: `jwt`, `verify_account`, `reset_password`, `lockout`, `password_complexity`, `audit`, `password_grace_period`
  - **Verify:** Rodauth routes appear in `rails routes | grep auth`

- [x] 3.2 Configure JWT settings: secret key, access TTL (15m), refresh TTL (30d), audience/issuer claims
  - **Verify:** Login returns valid JWT with correct claims

- [x] 3.3 Configure password complexity: min 12 chars, uppercase, lowercase, digit, special, max age 90 days, history 5
  - **Verify:** Weak passwords rejected with specific error messages

- [x] 3.4 Configure HaveIBeenPwned integration with `pwned` gem, 2s timeout, local fallback
  - **Verify:** Known breached password rejected; API timeout falls back gracefully

- [x] 3.5 Configure lockout: max 5 attempts, 30min duration, unlock via email link
  - **Verify:** 5 failed logins locks account; unlock email sent; link works

- [x] 3.6 Configure email verification: required before sensitive actions, resend rate limit
  - **Verify:** Unverified user gets 403 on protected endpoints; verification link works

- [x] 3.7 Configure password reset: time-limited token, single-use, invalidates on use
  - **Verify:** Reset email sent; token works once; reused token rejected

- [x] 3.8 Configure password history (last 5) and max age (90 days)
  - **Verify:** Reusing last 5 passwords rejected; old password expires after 90 days

## 4. JWT Authentication Layer

- [x] 4.1 Create `JwtAuthenticatable` concern for Bearer token authentication
  - **Verify:** `Current.user` and `Current.organization` resolved from Bearer token

- [x] 4.2 Replace `ApplicationController` authentication with JWT for API routes
  - **Verify:** API requests with Bearer token work; cookie session returns 401 on API

- [x] 4.3 Keep cookie sessions for admin UI routes (`/admin/*`)
  - **Verify:** Admin UI login still works with cookies; API endpoints reject cookies

- [x] 4.4 Implement refresh token storage: `RefreshToken` model with `jti`, `revoked_at`, rotation logic
  - **Verify:** Refresh creates new token; old token revoked; reused token detected

- [x] 4.5 Implement token revocation on logout and rotation
  - **Verify:** Logout revokes refresh token; reused rotated token rejected with family revocation

## 5. Rate Limiting

- [x] 5.1 Configure `rack-attack` throttles per design (auth endpoints per-IP, authenticated per-user)
  - **Verify:** Exceeding limits returns 429 with `Retry-After` header

- [x] 5.2 Add rate limit headers to all responses (`X-RateLimit-Limit`, `X-RateLimit-Remaining`, `Retry-After`)
  - **Verify:** Headers present on all responses; values accurate

- [x] 5.3 Make limits configurable via environment variables
  - **Verify:** Changing env vars changes limits without code change

## 6. Security Event Auditing

- [x] 6.1 Extend `AuditLog` model with security event action types
  - **Verify:** `AuditLog.actions` includes all security event types from design

- [x] 6.2 Add Rodauth hooks to log security events (failed_login, account_locked, password_changed, etc.)
  - **Verify:** Each security event creates `AuditLog` with correct metadata

- [x] 6.3 Add rate limit exceeded logging via Rack::Attack notification
  - **Verify:** 429 response creates `rate_limit_exceeded` audit entry with metadata

## 7. Controller & Route Updates

- [x] 7.1 Replace `SessionsController`/`RegistrationsController` with Rodauth endpoints
  - **Verify:** `rails routes | grep auth` shows Rodauth routes; old controllers removed
- [x] 7.2 Add custom endpoints where Rodauth doesn't cover: `/auth/logout` (revokes refresh), `/auth/refresh`
  - **Verify:** Custom endpoints work; integrate with Rodauth session
- [x] 7.3 Update `config/routes.rb` with new auth namespace and remove old routes
  - **Verify:** `rails routes` shows only new auth routes; no legacy routes
## 8. Database Seeds & Defaults

- [x] 8.1 Update seeds to create verified admin user for development
  - **Verify:** `rails db:seed` creates admin with verified email

- [x] 8.2 Ensure `organization_settings` defaults work with new auth (timezone, locale, etc.)
  - **Verify:** New orgs get correct defaults; settings work with JWT auth

## 9. Tests

- [x] 9.1 Request specs for JWT login, refresh, logout, registration
  - **Verify:** All auth endpoints return correct tokens/codes; invalid cases return 401/422

- [x] 9.2 Request specs for rate limiting on all throttled endpoints
  - **Verify:** 429 returned at correct threshold; headers present

- [x] 9.3 Request specs for password policy (complexity, breach, history, age)
  - **Verify:** Each policy rule tested; correct error messages

- [x] 9.4 Request specs for lockout and unlock flow
  - **Verify:** 5 failures locks; unlock email works; auto-unlock after duration

- [x] 9.5 Request specs for email verification and resend
  - **Verify:** Unverified blocked; verification works; resend rate limited

- [x] 9.6 Request specs for password reset flow
  - **Verify:** Token works once; expired/used rejected; password updated

- [x] 9.7 Request specs for security event audit logging
  - **Verify:** Each security event creates correct audit entry with metadata

- [x] 9.8 Integration test: full user journey from register → verify → login → access API → logout
  - **Verify:** End-to-end flow works with JWT tokens

- [x] 9.9 Run full test suite; ensure no regressions in existing functionality
  - **Verify:** `rails test` passes (155 tests); 0 failures, 0 errors

## 10. Documentation & Migration

- [x] 10.1 Update `README.md` with JWT authentication guide and migration notes
  - **Verify:** New developer can follow guide to authenticate API requests

- [x] 10.2 Add API documentation for new auth endpoints (OpenAPI/Swagger if available)
  - **Verify:** Documentation matches actual endpoints and responses

- [x] 10.3 Create migration guide for existing cookie-session clients
  - **Verify:** Guide explains token migration steps; example code provided

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied
- Verify the archived result
- Update main OpenSpec specs (`openspec/specs/`) with archived capabilities