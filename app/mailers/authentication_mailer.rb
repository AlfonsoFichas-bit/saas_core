class AuthenticationMailer < ApplicationMailer
  default from: ENV.fetch("DEFAULT_FROM_EMAIL", "no-reply@example.com")

  # Email de verificación de cuenta después del registro
  def verify_email(user:, token:)
    @user = user
    @token = token
    @verification_url = "#{default_url_options[:host]}/auth/verify_email?token=#{token}"

    mail(
      to: user.email,
      subject: "Verifica tu dirección de correo electrónico"
    )
  end

  # Email de reenvío de verificación
  def resend_verification(user:, token:)
    @user = user
    @token = token
    @verification_url = "#{default_url_options[:host]}/auth/verify_email?token=#{token}"

    mail(
      to: user.email,
      subject: "Reenvío: Verifica tu dirección de correo electrónico"
    )
  end

  # Email de restablecimiento de contraseña
  def reset_password(user:, token:)
    @user = user
    @token = token
    @reset_url = "#{default_url_options[:host]}/auth/reset_password?token=#{token}"

    mail(
      to: user.email,
      subject: "Restablece tu contraseña"
    )
  end

  # Email de desbloqueo de cuenta
  def unlock_account(user:, token:)
    @user = user
    @token = token
    @unlock_url = "#{default_url_options[:host]}/auth/unlock_account?token=#{token}"

    mail(
      to: user.email,
      subject: "Desbloquea tu cuenta"
    )
  end
end
