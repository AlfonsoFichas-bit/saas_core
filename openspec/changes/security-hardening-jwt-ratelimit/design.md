# Design

## Context

The current SaaS multi-tenant base uses cookie-based sessions (`has_secure_password` + Rails sessions) for authentication. While functional for a browser-based admin UI, this approach lacks:
- Stateless authentication for API consumers (mobile, SPA, third-party integrations)
- Rate limiting on auth endpoints
- Password strength enforcement and breach detection
- Account lockout after failed attempts
- Email verification flow
- Comprehensive security event auditing

The existing codebase includes: `User` model with `has_secure_password`, `SessionsController`/`RegistrationsController` using cookie sessions, `CurrentAttributes` for organization context, and `AuditLog` model with basic entity audit callbacks.

## Goals / Non-Goals

**Goals:**
- Replace cookie sessions with JWT Bearer tokens as primary API auth mechanism
- Add per-IP and per-user rate limiting via `rack-attack`
- Enforce strong passwords with HaveIBeenPwned breach detection
- Implement account lockout after failed attempts with email unlock
- Add email verification on registration and before sensitive operations
- Secure password reset via time-limited email tokens
- Extend audit logging to cover all security events
- Keep cookie sessions for browser admin UI only

**Non-Goals:**
- MFA / 2FA (future enhancement)
- OAuth / SSO providers (future enhancement)
- Session management UI for users
- Device fingerprinting / anomaly detection
- Passwordless login (magic links only)

## Decisions

### 1. JWT Implementation: `jwt` gem + custom controllers vs `devise-jwt` / `rodauth`

**Chosen:** `rodauth` (with `rodauth-jwt` and `rodauth-omniauth` if needed)

**Rationale:**
- `rodauth` provides all required features out of the box: JWT, refresh tokens with rotation, password reset, email verification, account lockout, password complexity, breach detection via HaveIBeenPwned, rate limiting hooks
- Single gem replaces `devise` + `devise-jwt` + `devise-pwned_password` + custom lockout/verification code
- Battle-tested, actively maintained, used in production at scale (GitLab, Shopify)
- Integrates with Rails via `rodauth-rails`; works with existing `User` model and `has_secure_password`

**Alternatives considered:**
- `devise` + `devise-jwt` + `devise-pwned_password` + custom lockout: More gems, more custom code for lockout/verification
- Custom JWT with `jwt` gem: Full control but significant boilerplate for rotation, revocation, reset, verification
- `devise-jwt` only: Still needs separate solutions for lockout, verification, breach detection

### 2. Refresh Token Storage: Database table vs Redis

**Chosen:** Database table `refresh_tokens`

**Rationale:**
- Consistent with existing PostgreSQL/SQLite setup; no additional infrastructure
- Enables token revocation queries, family tracking for rotation detection, audit trail
- Simpler than adding Redis dependency for this single use case
- SQLite supports it for development; PostgreSQL for production

**Schema:**
```ruby
create_table :refresh_tokens do |t|
  t.references :user, null: false, foreign_key: true
  t.string :token_digest, null: false  # bcrypt digest
  t.string :jti, null: false           # JWT ID for revocation
  t.datetime :expires_at, null: false
  t.datetime :revoked_at
  t.string :user_agent
  t.string :ip_address
  t.timestamps
end
add_index :refresh_tokens, :jti, unique: true
add_index :refresh_tokens, [:user_id, :revoked_at]
```

### 3. Rate Limiting: `rack-attack` with Rails cache store

**Chosen:** `rack-attack` backed by `Rails.cache` (SQLite in dev, Redis/Memcached in prod)

**Rationale:**
- Native Rails integration, minimal config
- Supports per-IP, per-user, per-endpoint rules
- Headers: `X-RateLimit-Limit`, `X-RateLimit-Remaining`, `Retry-After`

**Configuration:**
```ruby
# config/initializers/rack_attack.rb
class Rack::Attack
  # Auth endpoints - strict per-IP
  throttle('auth/login', limit: 5, period: 1.minute) { |req| req.ip if req.path == '/auth/login' && req.post? }
  throttle('auth/register', limit: 3, period: 1.hour) { |req| req.ip if req.path == '/auth/register' && req.post? }
  throttle('auth/refresh', limit: 10, period: 1.minute) { |req| req.ip if req.path == '/auth/refresh' && req.post? }
  throttle('auth/forgot_password', limit: 2, period: 1.hour) { |req| req.ip if req.path == '/auth/forgot_password' && req.post? }

  # Per-user authenticated limits
  throttle('user/password_change', limit: 5, period: 1.hour) { |req| current_user&.id if req.path == '/auth/password' && req.patch? }
  throttle('user/invitation', limit: 10, period: 1.hour) { |req| current_user&.id if req.path =~ /invitations/ && req.post? }

  # Standard headers
  self.throttled_responder = lambda do |env|
    retry_after = (env['rack.attack.match_data'] || {})[:period]
    [429, { 'Content-Type' => 'application/json', 'Retry-After' => retry_after.to_s }, [{ error: 'Rate limit exceeded' }.to_json]]
  end
end
```

### 4. Password Policy: `rodauth` built-in + `pwned` gem

**Chosen:** `rodauth` password complexity + `pwned` gem for HaveIBeenPwned

**Configuration:**
```ruby
# rodauth config
require 'pwned'
configure :password_complexity, min_length: 12, require_uppercase: true, require_lowercase: true, require_digit: true, require_special: true
configure :pwned_password, allow_password_reuse: false, max_password_age: 90.days
```

**HaveIBeenPwned integration:** `pwned` gem uses k-anonymity (first 5 chars of SHA-1). Fallback to local check if API unreachable.

### 5. Account Lockout: `rodauth` built-in

**Chosen:** `rodauth` lockout feature

**Configuration:**
```ruby
configure :lockout, max_invalid_logins: 5, lockout_duration: 30.minutes
# Unlock via email link (rodauth supports this)
```

### 6. Email Verification: `rodauth` built-in

**Chosen:** `rodauth` email verification feature

**Configuration:**
```ruby
configure :verify_account, verify_account_redirect: '/login', verify_account_email_subject: 'Verify your email'
```

### 7. Password Reset: `rodauth` built-in

**Chosen:** `rodauth` password reset feature

**Configuration:**
```ruby
configure :reset_password, reset_password_redirect: '/login', reset_password_email_subject: 'Reset your password'
```

### 7. Security Event Auditing: Extend existing `AuditLog`

**Chosen:** Extend existing `AuditLog` model with security event types

**New action types:**
- `failed_login`, `account_locked`, `account_unlocked`, `password_changed`, `password_reset_requested`, `password_reset_completed`, `email_verified`, `email_changed`, `token_revoked`, `rate_limit_exceeded`

**Metadata structure:**
```json
{
  "ip": "192.168.1.1",
  "user_agent": "Mozilla/5.0...",
  "email": "user@example.com",
  "reason": "invalid_credentials",
  "endpoint": "/auth/login",
  "limit_type": "per_ip"
}
```

### 8. Database Migrations

**New tables/columns:**
```ruby
# refresh_tokens table (see Decision 2)
# users table additions:
add_column :users, :email_verified, :boolean, default: false, null: false
add_column :users, :email_verification_token, :string
add_column :users, :email_verification_sent_at, :datetime
add_column :users, :password_reset_token, :string
add_column :users, :password_reset_sent_at, :datetime
add_column :users, :failed_login_attempts, :integer, default: 0, null: false
add_column :users, :locked_at, :datetime
add_column :users, :unlock_token, :string
add_column :users, :unlock_sent_at, :datetime
add_column :users, :last_password_change_at, :datetime
# password_history table for reuse prevention
create_table :password_histories do |t|
  t.references :user, null: false, foreign_key: true
  t.string :password_digest, null: false
  t.timestamps
end
add_index :password_histories, [:user_id, :created_at]
```

### 9. API Routes

```ruby
# config/routes.rb additions
namespace :auth do
  post 'login', to: 'sessions#create'
  post 'refresh', to: 'sessions#refresh'
  delete 'logout', to: 'sessions#destroy'
  post 'register', to: 'registrations#create'
  post 'forgot_password', to: 'passwords#forgot'
  post 'reset_password', to: 'passwords#reset'
  post 'verify_email', to: 'verifications#verify'
  post 'resend_verification', to: 'verifications#resend'
  post 'unlock_account', to: 'unlocks#unlock'
end
```

### 10. Configuration via Environment Variables

```env
# JWT
JWT_SECRET_KEY=...                    # 256-bit secret for signing
JWT_ACCESS_TOKEN_TTL=15m              # Access token TTL
JWT_REFRESH_TOKEN_TTL=30d             # Refresh token TTL

# Rate limiting (rack-attack uses these if set)
RATE_LIMIT_LOGIN_PER_MINUTE=5
RATE_LIMIT_REGISTER_PER_HOUR=3
RATE_LIMIT_REFRESH_PER_MINUTE=10
RATE_LIMIT_FORGOT_PASSWORD_PER_HOUR=2

# Password policy
PASSWORD_MIN_LENGTH=12
PASSWORD_REQUIRE_UPPERCASE=true
PASSWORD_REQUIRE_LOWERCASE=true
PASSWORD_REQUIRE_DIGIT=true
PASSWORD_REQUIRE_SPECIAL=true
PASSWORD_MAX_AGE_DAYS=90
PASSWORD_HISTORY_COUNT=5

# Lockout
LOCKOUT_MAX_ATTEMPTS=5
LOCKOUT_DURATION_MINUTES=30

# HaveIBeenPwned
HIBP_API_URL=https://api.pwnedpasswords.com/range/

# Email (rodauth uses these)
SENDGRID_API_KEY=...
DEFAULT_FROM_EMAIL=no-reply@example.com
```

## Risks / Trade-offs

| Risk | Mitigation |
|------|------------|
| **JWT secret rotation invalidates all tokens** | Support multiple active secrets; rotate gradually; short access token TTL limits exposure |
| **Refresh token database grows** | Background job purges expired/revoked tokens daily; index on `revoked_at` |
| **HaveIBeenPwned API latency/failure** | 2s timeout; fallback to local complexity check; log warning; async check for non-critical paths |
| **Rate limiting too aggressive for legitimate users** | Configurable via env; monitoring alerts on 429 rates; allowlist for known IPs |
| **Email delivery failures block verification/reset** | Retry with exponential backoff; dead letter queue; admin dashboard for manual override |
| **Migration from cookie sessions breaks existing clients** | Document migration guide; keep cookie sessions for admin UI; provide migration period with both auth methods |
| **Rodauth learning curve** | Team training; start with core features, add advanced later; extensive docs available |

## Migration Plan

1. **Add dependencies & config** — `rodauth`, `rodauth-rails`, `pwned`, `rack-attack`, `jwt` to Gemfile; initializers
2. **Database migrations** — Refresh tokens table, user columns, password history table
3. **Rodauth configuration** — Enable features: `jwt`, `verify_account`, `reset_password`, `lockout`, `password_complexity`, `audit`
4. **Replace auth controllers** — Replace `SessionsController`/`RegistrationsController` with Rodauth endpoints
5. **Add JWT authentication concern** — `JwtAuthenticatable` for `Current.user`/`Current.organization` resolution from Bearer token
5. **Rate limiting** — `rack-attack` initializer with env-configurable limits
6. **Audit log extensions** — Add security event types to `AuditLog`; call from Rodauth hooks
7. **Cookie session deprecation** — Keep for `/admin/*` routes; remove from API routes
8. **Tests** — Request specs for all new endpoints; security event audit tests; rate limit tests
8. **Deploy with feature flag** — Enable JWT auth behind flag; run both auth methods in parallel; monitor 401/429 rates; full cutover after validation

**Rollback:** Disable feature flag; cookie sessions remain for admin UI; API returns 401 with migration guide link.

## Open Questions

1. **Webhook secret encryption** — Should `webhooks_secret` in `organization_settings` be encrypted at rest? (Decision: defer to separate change)
2. **Device/session management UI** — Should users see and revoke their own refresh tokens? (Defer to future change)
3. **Impersonation / admin-as-user** — How should admin impersonation work with JWT? (Defer)
4. **Passwordless / magic links** — Add as alternative to password login? (Defer to future change)