# Proposal

## Why

The current SaaS multi-tenant base uses cookie-based sessions for authentication, which lacks JWT-based stateless authentication, rate limiting, password policies, account lockout, and other security controls needed for production deployment. This change adds a comprehensive security hardening layer to make the API production-ready.

## What Changes

- **New Capability: `auth/jwt`** — JWT-based authentication with access/refresh tokens, replacing cookie sessions as the primary auth mechanism for API consumers
- **New Capability: `auth/rate-limiting`** — Per-IP and per-user rate limiting on auth endpoints and sensitive operations
- **New Capability: `auth/password-policy`** — Configurable password strength requirements, account lockout after failed attempts, and secure password reset flow
- **New Capability: `auth/email-verification`** — Email verification on registration and before sensitive operations
- **Modified Capability: `core/auth`** — Existing cookie-based session auth is deprecated as primary mechanism; retained for backward compatibility with web admin panel
- **Modified Capability: `core/audit`** — Extended to log security-relevant events (failed logins, lockouts, password changes)

**BREAKING**: API clients must migrate from cookie sessions to JWT Bearer tokens. Cookie sessions remain for browser-based admin UI.

## Capabilities

### New Capabilities

- `auth/jwt`: JWT access/refresh token authentication with token rotation, revocation, and configurable expiry
- `auth/rate-limiting`: Per-IP and per-user rate limiting with configurable windows and limits per endpoint group
- `auth/password-policy`: Minimum length, complexity rules, breach detection (HaveIBeenPwned), account lockout after N failures, secure reset via email token
- `auth/email-verification`: Verification email on registration, resend logic, verification required before sensitive actions

### Modified Capabilities

- `core/auth`: Deprecate cookie sessions as primary API auth; retain for browser admin UI only
- `core/audit`: Add security event types (failed_login, account_locked, password_changed, token_revoked)

## Impact

**Affected code:**
- `app/controllers/sessions_controller.rb` — Replace with JWT token endpoints
- `app/controllers/registrations_controller.rb` — Add email verification flow
- `app/controllers/application_controller.rb` — Add JWT authentication concern
- `app/models/user.rb` — Add password policy validation, lockout tracking, reset tokens
- `config/routes.rb` — New JWT auth routes
- `Gemfile` — Add `jwt`, `rack-attack`, `devise` or `rodauth`, `bcrypt` (already present)

**New dependencies:**
- `jwt` — Token encoding/decoding
- `rack-attack` — Rate limiting
- `rodauth` or `devise-jwt` — Recommended for full auth flow (password reset, email verification, lockout)

**API contracts:**
- New `/auth/login` returns `{ access_token, refresh_token, expires_in }`
- New `/auth/refresh` rotates access token
- New `/auth/logout` revokes refresh token
- All authenticated endpoints accept `Authorization: Bearer <token>`
- Rate limit headers: `X-RateLimit-Limit`, `X-RateLimit-Remaining`, `Retry-After`

**Database:**
- Add `password_reset_token`, `password_reset_sent_at`, `email_verification_token`, `email_verified_at`, `failed_login_attempts`, `locked_at` to `users` table
- Add `revoked_at` to refresh token storage (new table or column)