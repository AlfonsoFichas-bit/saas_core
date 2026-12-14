# Spec Delta

## Purpose

Provides stateless JWT-based authentication with access/refresh token rotation, revocation, and configurable expiry for API consumers.

## ADDED Requirements

### Requirement: User can obtain access and refresh tokens via credentials
The system SHALL issue a short-lived access token and a long-lived refresh token when a user presents valid email and password.

#### Scenario: Successful login
- **WHEN** user POSTs valid email and password to `/auth/login`
- **THEN** system returns 200 with JSON body containing `access_token`, `refresh_token`, and `expires_in`

#### Scenario: Invalid credentials
- **WHEN** user POSTs invalid email or password to `/auth/login`
- **THEN** system returns 401 with error message

#### Scenario: Unverified email blocks login
- **WHEN** user with unverified email attempts login
- **THEN** system returns 403 with verification required message

### Requirement: Access token is a JWT with standard claims
The system SHALL issue access tokens as JWTs containing `sub` (user ID), `org` (organization ID), `iat`, `exp`, and `jti`.

#### Scenario: Token contains required claims
- **WHEN** access token is decoded
- **THEN** payload includes `sub`, `org`, `iat`, `exp`, `jti`

### Requirement: Access token expires within configured window
The system SHALL expire access tokens within a configurable short window (default 15 minutes).

#### Scenario: Expired access token rejected
- **WHEN** request uses access token past `exp`
- **THEN** system returns 401 with token expired message

### Requirement: Refresh token rotates on use
The system SHALL issue a new refresh token and revoke the old one when a client exchanges a valid refresh token.

#### Scenario: Successful token refresh
- **WHEN** client POSTs valid refresh token to `/auth/refresh`
- **THEN** system returns 200 with new `access_token` and `refresh_token`, and revokes the old refresh token

#### Scenario: Reused refresh token detected
- **WHEN** client POSTs a refresh token that was already used
- **THEN** system revokes the entire token family and returns 401

#### Scenario: Expired refresh token rejected
- **WHEN** client POSTs refresh token past its expiry
- **THEN** system returns 401 with token expired message

### Requirement: Access token can be revoked via logout
The system SHALL revoke the current refresh token when user logs out.

#### Scenario: Logout revokes refresh token
- **WHEN** user POSTs to `/auth/logout` with valid refresh token
- **THEN** system revokes the refresh token and returns 204

### Requirement: Authorization header with Bearer token authenticates requests
The system SHALL accept `Authorization: Bearer <access_token>` on all authenticated endpoints and resolve the user and organization context.

#### Scenario: Valid bearer token grants access
- **WHEN** request includes valid `Authorization: Bearer <token>`
- **THEN** request proceeds with `Current.user` and `Current.organization` set

#### Scenario: Missing or invalid token returns 401
- **WHEN** request lacks valid Bearer token
- **THEN** system returns 401