class AuditLog < ApplicationRecord
  belongs_to :actor, class_name: "User", optional: true
  belongs_to :organization, optional: true

  validates :action, presence: true

  serialize :metadata, coder: JSON

  # Crea un registro de auditoría.
  # actor: usuario que actuó (opcional)
  # organization: organización activa (opcional)
  # action: string que describe la acción
  # metadata: hash con detalles opcionales
  def self.log!(action:, metadata: {}, actor: nil, organization: nil)
    actor ||= Thread.current[:audit_actor]
    organization ||= Thread.current[:audit_organization]

    create!(
      actor: actor,
      organization: organization,
      action: action,
      metadata: metadata,
    )
  rescue => e
    Rails.logger.error("Audit log failed: #{e.message}")
    nil
  end

  # Establece el contexto de auditoría para el hilo actual (llamado por el controller)
  def self.set_context(actor:, organization:)
    Thread.current[:audit_actor] = actor
    Thread.current[:audit_organization] = organization
  end

  # Limpia el contexto de auditoría (llamado por el controller al terminar el request)
  def self.reset_context!
    Thread.current[:audit_actor] = nil
    Thread.current[:audit_organization] = nil
  end
end
