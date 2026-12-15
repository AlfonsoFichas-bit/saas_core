# frozen_string_literal: true

require "ipaddr"
require "uri"

class OrganizationSetting < ApplicationRecord
  belongs_to :organization

  VALUE_TYPES = %w[string boolean integer float json].freeze
  URL_KEYS = %w[webhooks_url branding_logo_url].freeze

  BLOCKED_IP_RANGES = [
    IPAddr.new("0.0.0.0/8"),
    IPAddr.new("10.0.0.0/8"),
    IPAddr.new("100.64.0.0/10"),
    IPAddr.new("127.0.0.0/8"),
    IPAddr.new("169.254.0.0/16"),
    IPAddr.new("172.16.0.0/12"),
    IPAddr.new("192.168.0.0/16"),
    IPAddr.new("::1/128"),
    IPAddr.new("fc00::/7"),
    IPAddr.new("fe80::/10")
  ].freeze

  CATALOG = {
    "display_name" => { type: "string", required: true, default: ->(org) { org.name } },
    "timezone" => { type: "string", required: true, default: "UTC" },
    "locale" => { type: "string", required: false, default: "es" },
    "currency" => { type: "string", required: false, default: "USD" },
    "branding_primary_color" => { type: "string", required: false, default: "#2563eb" },
    "branding_logo_url" => { type: "string", required: false, default: nil },
    "notifications_email_enabled" => { type: "boolean", required: false, default: true },
    "webhooks_url" => { type: "string", required: false, default: nil },
    "webhooks_secret" => { type: "string", required: false, default: nil, secret: true },
    "features_json" => { type: "json", required: false, default: {} }
  }.freeze

  validates :key, presence: true, inclusion: { in: CATALOG.keys }
  validates :value_type, inclusion: { in: VALUE_TYPES }
  validates :organization_id, uniqueness: { scope: :key, conditions: -> { where(deleted_at: nil) } }
  validate :safe_external_url, if: -> { URL_KEYS.include?(key) && value.present? }

  scope :active, -> { where(deleted_at: nil) }
  scope :by_key, ->(key) { where(key: key) }

  after_create :audit_create
  after_commit :audit_update, on: :update
  after_commit :audit_destroy, on: :destroy

  def self.secret_key?(key)
    CATALOG.dig(key, :secret) == true
  end

  def secret?
    self.class.secret_key?(key)
  end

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
    entry = CATALOG[key]
    return nil unless entry

    setting = active.find_by(organization: organization, key: key)
    return setting if setting

    default_val = default_for(key, organization)
    return nil if default_val.nil? && !entry[:required]

    serialized = entry[:type] == "json" && !default_val.is_a?(String) ? default_val.to_json : default_val.to_s

    create!(
      organization: organization,
      key: key,
      value: serialized,
      value_type: entry[:type]
    )
  end

  private

  def safe_external_url
    uri = URI.parse(value.to_s.strip)

    unless uri.is_a?(URI::HTTPS) && uri.host.present?
      errors.add(:value, "debe ser una URL HTTPS válida")
      return
    end

    host = uri.host.downcase
    if host == "localhost" || host.end_with?(".localhost", ".local", ".internal")
      errors.add(:value, "no puede apuntar a direcciones internas o locales")
      return
    end

    begin
      ip = IPAddr.new(host)
      if BLOCKED_IP_RANGES.any? { |range| range.include?(ip) }
        errors.add(:value, "no puede apuntar a direcciones IP privadas o locales")
      end
    rescue IPAddr::InvalidAddressError
      # Hostname (no IP literal) — permitido si no es dominio interno
    end
  rescue URI::InvalidURIError
    errors.add(:value, "debe ser una URL HTTPS válida")
  end

  def audit_create
    AuditLog.log!(
      action: "create",
      actor: Thread.current[:audit_actor],
      organization: organization,
      metadata: {
        resource_type: "OrganizationSetting",
        resource_id: id,
        key: key,
        value_type: value_type,
        value: secret? ? "[FILTERED]" : value
      }
    )
  end

  def audit_update
    changes = saved_changes.except("updated_at")
    changes["value"] = ["[FILTERED]", "[FILTERED]"] if secret? && changes.key?("value")

    AuditLog.log!(
      action: "update",
      actor: Thread.current[:audit_actor],
      organization: organization,
      metadata: {
        resource_type: "OrganizationSetting",
        resource_id: id,
        key: key,
        changes: changes
      }
    )
  end

  def audit_destroy
    AuditLog.log!(
      action: "destroy",
      actor: Thread.current[:audit_actor],
      organization: organization,
      metadata: {
        resource_type: "OrganizationSetting",
        resource_id: id,
        key: key,
        value_type: value_type
      }
    )
  end
end