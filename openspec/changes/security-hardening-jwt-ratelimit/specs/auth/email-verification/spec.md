# Spec Delta

## Purpose

Ensures user email addresses are verified before granting full access, with resend logic and verification required before sensitive operations.

## ADDED Requirements

### Requirement: New registrations require email verification
The system SHALL send a verification email on registration and require verification before granting full access.

#### Scenario: Verification email sent on registration
- **WHEN** user registers with email and password
- **THEN** system sends verification email with time-limited token

#### Scenario: Unverified user cannot access protected resources
- **WHEN** unverified user accesses authenticated endpoint
- **THEN** system returns 403 with verification required message

#### Scenario: Valid verification token activates account
- **WHEN** user clicks valid verification token link
- **THEN** system marks email as verified and redirects to login

#### Scenario: Expired or invalid token rejected
- **WHEN** user submits expired or invalid verification token
- **THEN** system returns 400 with token invalid message

### Requirement: Resend verification email on demand
The system SHALL allow resending the verification email with rate limiting.

#### Scenario: Resend works after initial send
- **WHEN** user requests verification resend
- **THEN** system sends new verification email

#### Scenario: Resend rate limited
- **WHEN** user requests resend more than 3 times per hour
- **THEN** system returns 429

### Requirement: Verification required before sensitive operations
The system SHALL require email verification before allowing sensitive operations.

#### Scenario: Email change requires verification
- **WHEN** unverified user attempts to change email
- **THEN** system returns 403 with verification required message

#### Scenario: Password reset requires verification
- **WHEN** unverified user requests password reset
- **THEN** system returns 403 with verification required message

#### Scenario: Team invitation requires verification
- **WHEN** unverified user sends invitation
- **THEN** system returns 403 with verification required message

### Requirement: Email change triggers re-verification
The system SHALL require re-verification when a user changes their email address.

#### Scenario: Email change sends new verification
- **WHEN** user changes email address
- **THEN** system sends verification email to new address and marks email as unverified

#### Scenario: Old email remains active until new verified
- **WHEN** user changes email but hasn't verified new one
- **THEN** system allows login with old email until new is verified