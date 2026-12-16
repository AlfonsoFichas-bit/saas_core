# frozen_string_literal: true

require "test_helper"

class InvitationMailerTest < ActionMailer::TestCase
  setup do
    @organization = create(:organization, name: "Acme Corp")
    @inviter = create(:user, email: "owner@acme.com")
    @invitation = create(
      :invitation,
      organization: @organization,
      invited_by: @inviter,
      email: "nuevo@acme.com",
      role: "admin"
    )
  end

  test "invite envía destinatario, remitente, asunto y enlace con token codificado en HTML y texto" do
    raw_token = "tok+inv/123="
    mail = InvitationMailer.invite(invitation: @invitation, raw_token: raw_token)

    assert_equal ["nuevo@acme.com"], mail.to
    assert_equal [RodauthConfig::DEFAULT_FROM_EMAIL], mail.from
    assert_equal "Te han invitado a unirte a Acme Corp", mail.subject

    expected_query = "token=#{ERB::Util.url_encode(raw_token)}"
    text_body = mail.text_part.body.to_s
    html_body = mail.html_part.body.to_s

    assert_includes text_body, "/invitations/accept?#{expected_query}"
    assert_includes text_body, "Acme Corp"
    assert_includes text_body, "owner@acme.com"
    assert_includes text_body, "admin"

    assert_includes html_body, "/invitations/accept?#{expected_query}"
    assert_includes html_body, "Acme Corp"
    assert_includes html_body, "owner@acme.com"
    assert_includes html_body, "admin"
  end

  test "invite escapa HTML en el nombre de la organización y limpia saltos de línea en asunto" do
    @organization.update!(name: "<script>alert(1)</script> Org")
    mail = InvitationMailer.invite(invitation: @invitation, raw_token: "safe_token_123")

    html_body = mail.html_part.body.to_s
    assert_not_includes html_body, "<script>alert(1)</script>"
    assert_includes html_body, "&lt;script&gt;alert(1)&lt;/script&gt;"
    assert_not_includes mail.subject, "\n"
    assert_not_includes mail.subject, "\r"
  end

  test "invite soporta invitación sin invited_by sin fallar" do
    invitation = build(
      :invitation,
      organization: @organization,
      invited_by: nil,
      email: "nuevo@acme.com",
      role: "member",
      expires_at: 72.hours.from_now
    )

    mail = InvitationMailer.invite(invitation: invitation, raw_token: "token_sin_inviter")

    assert_equal ["nuevo@acme.com"], mail.to
    assert_includes mail.text_part.body.to_s, "Has sido invitado a unirte"
    assert_includes mail.html_part.body.to_s, "Has sido invitado a unirte"
  end

  test "invite evita doble slash cuando FRONTEND_URL termina en barra" do
    previous_url = ENV["FRONTEND_URL"]
    ENV["FRONTEND_URL"] = "https://app.acme.com/"

    mail = InvitationMailer.invite(invitation: @invitation, raw_token: "token_url_123")
    assert_includes mail.text_part.body.to_s, "https://app.acme.com/invitations/accept?token=token_url_123"
    assert_not_includes mail.text_part.body.to_s, "//invitations/accept"
  ensure
    ENV["FRONTEND_URL"] = previous_url
  end

  test "invite falla explícitamente si raw_token está vacío" do
    assert_raises(ArgumentError) do
      InvitationMailer.invite(invitation: @invitation, raw_token: "").message
    end
  end
end
