# Spec Delta

## Purpose

Enforces per-IP and per-user rate limits on authentication endpoints and sensitive operations to prevent brute-force and abuse.

## ADDED Requirements

### Requirement: Auth endpoints have strict per-IP rate limits
The system SHALL enforce a strict per-IP rate limit on `/auth/login`, `/auth/register`, `/auth/refresh`, and `/auth/forgot-password` endpoints.

#### Scenario: Login endpoint rate limited
- **WHEN** client exceeds 5 login attempts per minute from same IP
- **THEN** system returns 429 with `Retry-After` header

#### Scenario: Registration rate limited
- **WHEN** client exceeds 3 registrations per hour from same IP
- **THEN** system returns 429

#### Scenario: Password reset requests rate limited
- **WHEN** client exceeds 2 password reset requests per hour from same IP
- **THEN** system returns 429

### Requirement: Authenticated endpoints have per-user rate limits
The system SHALL enforce per-user rate limits on sensitive authenticated operations.

#### Scenario: Password change rate limited
- **WHEN** user attempts more than 5 password changes per hour
- **THEN** system returns 429

#### Scenario: Email change rate limited
- **WHEN** user attempts more than 3 email changes per hour
- **THEN** system returns 429

#### Scenario: Invitation sending rate limited
- **WHEN** user sends more than 10 invitations per hour
- **THEN** system returns 429

### Requirement: Rate limit headers included in responses
The system SHALL include standard rate limit headers in all rate-limited responses.

#### Scenario: Response includes rate limit headers
- **WHEN** request hits a rate-limited endpoint
- **THEN** response includes `X-RateLimit-Limit`, `X-RateLimit-Remaining`, `Retry-After` (when limited)

### Requirement: Rate limits are configurable via environment
The system SHALL allow configuring rate limit windows and thresholds via environment variables.

#### Scenario: Limits adjustable via config
- **WHEN** `RATE_LIMIT_LOGIN_PER_MINUTE` is set
- **THEN** login endpoint uses that value instead of default