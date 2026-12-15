# frozen_string_literal: true

require "test_helper"

class AuthenticationMailerTest < ActionMailer::TestCase
  setup do
    @user = create(:user, email: "mailer@ejemplo.com")
  end

  test "verify_email incluye destinatario, asunto y URL con verification_token codificado" do
    raw_token = "tok+verify/123="
    mail = AuthenticationMailer.verify_email(user: @user, token: raw_token)

    assert_equal [@user.email], mail.to
    assert_equal [RodauthConfig::DEFAULT_FROM_EMAIL], mail.from
    assert_equal "Verifica tu dirección de correo electrónico", mail.subject

    expected_query = "verification_token=#{ERB::Util.url_encode(raw_token)}"
    assert_includes mail.text_part.body.to_s, "/auth/verify-email?#{expected_query}"
    assert_includes mail.html_part.body.to_s, "/auth/verify-email?#{expected_query}"
  end

  test "resend_verification incluye asunto de reenvío y verification_token" do
    raw_token = "tok_resend_456"
    mail = AuthenticationMailer.resend_verification(user: @user, token: raw_token)

    assert_equal [@user.email], mail.to
    assert_equal "Reenvío: Verifica tu dirección de correo electrónico", mail.subject
    assert_includes mail.text_part.body.to_s, "verification_token=#{raw_token}"
    assert_includes mail.html_part.body.to_s, "verification_token=#{raw_token}"
  end

  test "reset_password incluye asunto y URL con reset_token" do
    raw_token = "tok_reset_789"
    mail = AuthenticationMailer.reset_password(user: @user, token: raw_token)

    assert_equal [@user.email], mail.to
    assert_equal "Restablece tu contraseña", mail.subject
    assert_includes mail.text_part.body.to_s, "/auth/reset-password?reset_token=#{raw_token}"
    assert_includes mail.html_part.body.to_s, "/auth/reset-password?reset_token=#{raw_token}"
  end

  test "unlock_account incluye asunto y URL con unlock_token" do
    raw_token = "tok_unlock_012"
    mail = AuthenticationMailer.unlock_account(user: @user, token: raw_token)

    assert_equal [@user.email], mail.to
    assert_equal "Desbloquea tu cuenta", mail.subject
    assert_includes mail.text_part.body.to_s, "/auth/unlock-account?unlock_token=#{raw_token}"
    assert_includes mail.html_part.body.to_s, "/auth/unlock-account?unlock_token=#{raw_token}"
  end
end
