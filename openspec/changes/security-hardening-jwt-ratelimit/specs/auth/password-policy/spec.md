# Spec Delta

## Purpose

Enforces strong password requirements, detects compromised passwords, locks accounts after failed attempts, and provides secure password reset via email token.

## ADDED Requirements

### Requirement: Passwords must meet configurable strength policy
The system SHALL reject passwords that do not meet the configured strength policy.

#### Scenario: Minimum length enforced
- **WHEN** user sets password shorter than 12 characters
- **THEN** system returns 422 with minimum length error

#### Scenario: Complexity requirements enforced
- **WHEN** user sets password without uppercase, lowercase, digit, and special character
- **THEN** system returns 422 with complexity requirements message

#### Scenario: Common passwords rejected
- **WHEN** user sets password found in common password list
- **THEN** system returns 422 with "password too common" message

### Requirement: Compromised passwords detected via HaveIBeenPwned
The system SHALL check new passwords against the HaveIBeenPwned API (k-anonymity model) and reject compromised passwords.

#### Scenario: Compromised password rejected
- **WHEN** user sets password found in breach database
- **THEN** system returns 422 with "password appears in data breach" message

#### Scenario: API failure falls back to local check
- **WHEN** HaveIBeenPwned API is unreachable
- **THEN** system logs warning and proceeds with local checks only

### Requirement: Account locked after consecutive failed login attempts
The system SHALL lock an account after a configurable number of consecutive failed login attempts.

#### Scenario: Account locked after 5 failures
- **WHEN** user fails login 5 times consecutively
- **THEN** system locks account and returns 423 with lockout message

#### Scenario: Lockout resets on successful login
- **WHEN** locked user logs in successfully (after unlock)
- **THEN** failed attempts counter resets to 0

#### Scenario: Lockout expires after configured window
- **WHEN** account is locked for 30 minutes
- **THEN** system automatically unlocks and resets failed attempts

### Requirement: Account unlock via email link
The system SHALL allow unlocking a locked account via a time-limited email link.

#### Scenario: Unlock link sent on lockout
- **WHEN** account is locked
- **THEN** system sends unlock email with time-limited token

#### Scenario: Valid unlock token unlocks account
- **WHEN** user clicks valid unlock token link
- **THEN** system unlocks account and redirects to login

### Requirement: Secure password reset via email token
The system SHALL allow password reset via a time-limited, single-use email token.

#### Scenario: Reset token sent on request
- **WHEN** user requests password reset
- **THEN** system sends email with time-limited, single-use reset token

#### Scenario: Valid reset token allows password change
- **WHEN** user submits valid reset token with new password
- **THEN** system updates password, invalidates token, and logs security event

#### Scenario: Used or expired reset token rejected
- **WHEN** user submits used or expired reset token
- **THEN** system returns 400 with token invalid message

### Requirement: Password change requires current password
The system SHALL require the current password when changing password while logged in.

#### Scenario: Current password required for change
- **WHEN** authenticated user changes password
- **THEN** system requires current password in request

### Requirement: Password history prevents reuse
The system SHALL prevent reuse of the last 5 passwords.

#### Scenario: Recent password rejected
- **WHEN** user sets password matching one of last 5
- **THEN** system returns 422 with "password recently used" message