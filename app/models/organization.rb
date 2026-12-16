class Organization < ApplicationRecord
  PLANS = {
    "free" => {
      max_members: 5,
      max_projects: 10,
      audit_logs_retention_days: 30,
      webhooks_enabled: false
    }.freeze,
    "pro" => {
      max_members: 50,
      max_projects: 100,
      audit_logs_retention_days: 365,
      webhooks_enabled: true
    }.freeze,
    "enterprise" => {
      max_members: nil,
      max_projects: nil,
      audit_logs_retention_days: nil,
      webhooks_enabled: true
    }.freeze
  }.freeze

  has_many :memberships, dependent: :destroy
  has_many :users, through: :memberships
  has_many :invitations, dependent: :destroy
  has_many :projects, dependent: :destroy
  has_many :settings, class_name: "OrganizationSetting", dependent: :destroy
  has_many :audit_logs, dependent: :nullify

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: { case_sensitive: false }, format: { with: /\A[a-z0-9-]+\z/, message: "solo letras minúsculas, números y guiones" }
  validates :plan, presence: true, inclusion: { in: PLANS.keys }

  scope :active, -> { where(deleted_at: nil) }

  after_create :audit_create
  after_commit :audit_update, on: :update
  after_commit :audit_destroy, on: :destroy

  def soft_delete!
    update!(deleted_at: Time.current)
  end

  def active?
    deleted_at.nil?
  end

  def owners
    memberships.where(role: "owner", state: "active")
  end

  def has_multiple_owners?
    owners.count > 1
  end

  def plan_limits
    PLANS.fetch(plan, PLANS["free"])
  end

  def limit_for(resource)
    plan_limits[resource.to_sym]
  end

  def entitlement?(feature)
    plan_limits[feature.to_sym] == true
  end

  def within_limit?(resource, current_count)
    limit = limit_for(resource)
    return true if limit.nil?

    current_count < limit
  end

  def occupied_seats_count
    memberships.active.count + invitations.pending.count
  end

  private

  def audit_create
    AuditLog.log!(
      action: "create",
      actor: Thread.current[:audit_actor],
      organization: self,
      metadata: { resource_type: "Organization", resource_id: id, name: name, slug: slug }
    )
  end

  def audit_update
    action = saved_change_to_attribute?(:deleted_at) ? "soft_delete" : "update"
    AuditLog.log!(
      action: action,
      actor: Thread.current[:audit_actor],
      organization: self,
      metadata: {
        resource_type: "Organization",
        resource_id: id,
        name: name,
        slug: slug,
        changes: saved_changes.except("updated_at")
      }
    )
  end

  def audit_destroy
    AuditLog.log!(
      action: "destroy",
      actor: Thread.current[:audit_actor],
      organization: self,
      metadata: { resource_type: "Organization", resource_id: id, name: name, slug: slug }
    )
  end
end
