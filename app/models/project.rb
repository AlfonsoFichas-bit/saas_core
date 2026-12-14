class Project < ApplicationRecord
  belongs_to :organization

  STATUSES = %w[active archived].freeze

  validates :name, presence: true
  validates :status, inclusion: { in: STATUSES }

  scope :active, -> { where(status: "active", deleted_at: nil) }
  scope :archived, -> { where(status: "archived", deleted_at: nil) }
  scope :not_deleted, -> { where(deleted_at: nil) }

  after_create :audit_create
  after_commit :audit_update, on: :update
  after_commit :audit_destroy, on: :destroy

  def soft_delete!
    update!(deleted_at: Time.current)
  end

  def active?
    deleted_at.nil? && status == "active"
  end

  private

  def audit_create
    AuditLog.log!(
      action: "create",
      actor: Thread.current[:audit_actor],
      organization: self.organization,
      metadata: {
        resource_type: "Project",
        resource_id: id,
        name: name,
        status: status
      }
    )
  end

  def audit_update
    action = saved_change_to_attribute?(:deleted_at) ? "soft_delete" : "update"
    AuditLog.log!(
      action: action,
      actor: Thread.current[:audit_actor],
      organization: self.organization,
      metadata: {
        resource_type: "Project",
        resource_id: id,
        name: name,
        status: status,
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
        resource_type: "Project",
        resource_id: id,
        name: name,
        status: status
      }
    )
  end
end
