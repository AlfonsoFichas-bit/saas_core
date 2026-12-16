# frozen_string_literal: true

class InvitationMailer < ApplicationMailer
  default from: RodauthConfig::DEFAULT_FROM_EMAIL

  def invite(invitation:, raw_token:)
    raise ArgumentError, "raw_token is required" if raw_token.blank?

    @invitation = invitation
    @organization = invitation.organization
    @invited_by = invitation.invited_by
    @accept_url = "#{frontend_base_url}/invitations/accept?token=#{ERB::Util.url_encode(raw_token)}"

    safe_org_name = @organization.name.to_s.tr("\r\n", " ").squish

    mail(
      to: invitation.email,
      subject: "Te han invitado a unirte a #{safe_org_name}"
    )
  end

  private

  def frontend_base_url
    ENV.fetch("FRONTEND_URL") { default_url_options[:host].to_s }.to_s.chomp("/")
  end
end
