# Spec Delta

## MODIFIED Requirements

### Requirement: Cookie-based sessions are deprecated for API authentication
The system SHALL accept JWT Bearer tokens as the primary authentication mechanism for API endpoints, while retaining cookie sessions only for browser-based admin UI.

#### Scenario: API endpoints accept Bearer tokens
- **WHEN** request includes `Authorization: Bearer <valid-jwt>`
- **THEN** request authenticates successfully

#### Scenario: Cookie session works for browser UI
- **WHEN** browser request includes valid session cookie
- **THEN** request authenticates successfully for admin UI routes

#### Scenario: Cookie session rejected on API endpoints
- **WHEN** API request uses cookie session without Bearer token
- **THEN** system returns 401 directing to JWT authentication

### Requirement: Login endpoint returns JWT tokens instead of setting cookie
The system SHALL return access and refresh tokens in JSON response instead of setting session cookie.

#### Scenario: Login returns tokens
- **WHEN** user POSTs valid credentials to `/auth/login`
- **THEN** response contains `access_token`, `refresh_token`, `expires_in` without `Set-Cookie` header

#### Scenario: Browser admin UI can still use cookies
- **WHEN** browser submits credentials to admin login form
- **THEN** system sets session cookie for admin UI session

### Requirement: Logout revokes tokens instead of clearing cookie
The system SHALL revoke refresh tokens on logout instead of clearing session cookie.

#### Scenario: API logout revokes refresh token
- **WHEN** client POSTs to `/auth/logout` with refresh token
- **THEN** refresh token is revoked and access token becomes invalid

#### Scenario: Admin UI logout clears cookie
- **WHEN** browser submits logout in admin UI
- **THEN** session cookie is cleared