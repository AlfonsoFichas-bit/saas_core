class Organization < ApplicationRecord
  has_many :memberships, dependent: :destroy
  has_many :users, through: :memberships
  has_many :invitations, dependent: :destroy
  has_many :projects, dependent: :destroy
  has_many :settings, class_name: "OrganizationSetting", dependent: :destroy

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: { case_sensitive: false }, format: { with: /\A[a-z0-9-]+\z/, message: "solo letras minúsculas, números y guiones" }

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
