class OrganizationSetting < ApplicationRecord
  belongs_to :organization

  VALUE_TYPES = %w[string boolean integer float json].freeze

  CATALOG = {
    "display_name" => { type: "string", required: true, default: ->(org) { org.name } },
    "timezone" => { type: "string", required: true, default: "UTC" },
    "locale" => { type: "string", required: false, default: "es" },
    "currency" => { type: "string", required: false, default: "USD" },
    "branding_primary_color" => { type: "string", required: false, default: "#2563eb" },
    "branding_logo_url" => { type: "string", required: false, default: nil },
    "notifications_email_enabled" => { type: "boolean", required: false, default: true },
    "webhooks_url" => { type: "string", required: false, default: nil },
    "webhooks_secret" => { type: "string", required: false, default: nil },
    "features_json" => { type: "json", required: false, default: {} }
  }.freeze

  validates :key, presence: true, inclusion: { in: CATALOG.keys }
  validates :value_type, inclusion: { in: VALUE_TYPES }
  validates :organization_id, uniqueness: { scope: :key, conditions: -> { where(deleted_at: nil) } }

  scope :active, -> { where(deleted_at: nil) }
  scope :by_key, ->(key) { where(key: key) }

  after_create :audit_create
  after_commit :audit_update, on: :update
  after_commit :audit_destroy, on: :destroy

  # Coacciona el valor al tipo correcto
  def coerce_value(raw)
    case value_type
    when "boolean"
      case raw
      when true, "true", "1", 1 then true
      when false, "false", "0", 0 then false
      else false
      end
    when "integer"
      raw.to_i
    when "float"
      raw.to_f
    when "json"
      raw.is_a?(String) ? JSON.parse(raw) : raw
    else
      raw.to_s
    end
  end

  # Valor tipado para lectura
  def typed_value
    coerce_value(value)
  end

  # Valor por defecto del catálogo
  def self.default_for(key, organization = nil)
    entry = CATALOG[key]
    return nil unless entry

    default = entry[:default]
    default.respond_to?(:call) ? default.call(organization) : default
  end

  # Obtiene o crea el setting con valor por defecto
  def self.get(organization, key)
    setting = active.find_by(organization: organization, key: key)
    return setting if setting

    default_val = default_for(key, organization)
    return nil if default_val.nil? && !CATALOG[key][:required]

    create!(
      organization: organization,
      key: key,
      value: default_val.to_s,
      value_type: CATALOG[key][:type]
    )
  end

  private

  def audit_create
    AuditLog.log!(
      action: "create",
      actor: Thread.current[:audit_actor],
      organization: self.organization,
      metadata: {
        resource_type: "OrganizationSetting",
        resource_id: id,
        key: key,
        value_type: value_type,
        value: value
      }
    )
  end

  def audit_update
    AuditLog.log!(
      action: "update",
      actor: Thread.current[:audit_actor],
      organization: self.organization,
      metadata: {
        resource_type: "OrganizationSetting",
        resource_id: id,
        key: key,
        changes: saved_changes.except("updated_at")
      }
    )
  end

  def audit_destroy
    AuditLog.log!(
      action: "destroy",
      actor: Thread.current[:audit_actor],
      organization: self.organization,
      metadata: {
        resource_type: "OrganizationSetting",
        resource_id: id,
        key: key,
        value_type: value_type
      }
    )
  end
end