# Spec Delta

## MODIFIED Requirements

### Requirement: Security events are logged to audit log
The system SHALL log security-relevant events to the audit log with actor, organization, action, and metadata.

#### Scenario: Failed login attempt logged
- **WHEN** login fails due to invalid credentials
- **THEN** audit log records `failed_login` with `actor_id` (user ID if known), `organization_id` (if resolved), `metadata` containing `email`, `ip`, `reason`

#### Scenario: Account lockout logged
- **WHEN** account is locked after failed attempts
- **THEN** audit log records `account_locked` with `actor_id`, `organization_id`, `metadata` containing `failed_attempts`, `lockout_duration`

#### Scenario: Account unlock logged
- **WHEN** account is unlocked via email link
- **THEN** audit log records `account_unlocked` with `actor_id`, `organization_id`, `metadata` containing `unlock_method` (email_link)

#### Scenario: Password change logged
- **WHEN** user changes password (via reset or while logged in)
- **THEN** audit log records `password_changed` with `actor_id`, `organization_id`, `metadata` containing `method` (reset|change), `ip`

#### Scenario: Password reset requested logged
- **WHEN** user requests password reset
- **THEN** audit log records `password_reset_requested` with `actor_id`, `organization_id`, `metadata` containing `email`, `ip`

#### Scenario: Password reset completed logged
- **WHEN** user completes password reset via token
- **THEN** audit log records `password_reset_completed` with `actor_id`, `organization_id`, `metadata` containing `ip`

#### Scenario: Email verification logged
- **WHEN** user verifies email via token
- **THEN** audit log records `email_verified` with `actor_id`, `organization_id`, `metadata` containing `email`, `ip`

#### Scenario: Email change logged
- **WHEN** user changes email address
- **THEN** audit log records `email_changed` with `actor_id`, `organization_id`, `metadata` containing `old_email`, `new_email`, `ip`

#### Scenario: Token revocation logged
- **WHEN** refresh token is revoked (logout or rotation)
- **THEN** audit log records `token_revoked` with `actor_id`, `organization_id`, `metadata` containing `reason` (logout|rotation|security), `ip`

#### Scenario: Rate limit exceeded logged
- **WHEN** request is blocked by rate limiter
- **THEN** audit log records `rate_limit_exceeded` with `actor_id` (if authenticated), `organization_id` (if resolved), `metadata` containing `endpoint`, `ip`, `limit_type`