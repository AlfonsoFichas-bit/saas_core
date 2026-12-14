class Membership < ApplicationRecord
  belongs_to :user
  belongs_to :organization

  ROLES = %w[owner admin member viewer].freeze
  STATES = %w[active suspended].freeze

  validates :role, inclusion: { in: ROLES }
  validates :state, inclusion: { in: STATES }

  scope :active, -> { where(state: "active") }
  scope :suspended, -> { where(state: "suspended") }
  scope :owners, -> { where(role: "owner") }
  scope :admins, -> { where(role: %w[owner admin]) }

  after_create :audit_create
  after_commit :audit_update, on: :update
  after_commit :audit_destroy, on: :destroy

  def owner?
    role == "owner"
  end

  def admin?
    role.in?(%w[owner admin])
  end

  def member?
    role == "member"
  end

  def can_manage?(other_membership)
    return false if self == other_membership
    return true if owner? && other_membership.member?
    return true if owner? && other_membership.admin? && organization.has_multiple_owners?
    return true if admin? && other_membership.member?
    false
  end

  private

  def audit_create
    AuditLog.log!(
      action: "create",
      actor: Thread.current[:audit_actor],
      organization: self.organization,
      metadata: {
        resource_type: "Membership",
        resource_id: id,
        user_id: user_id,
        role: role,
        state: state
      }
    )
  end

  def audit_update
    if saved_change_to_attribute?(:role)
      action = "cambiar_rol"
    elsif saved_change_to_attribute?(:state)
      action = state == "suspended" ? "suspender_miembro" : "reactivar_miembro"
    else
      action = "update"
    end

    AuditLog.log!(
      action: action,
      actor: Thread.current[:audit_actor],
      organization: self.organization,
      metadata: {
        resource_type: "Membership",
        resource_id: id,
        user_id: user_id,
        role: role,
        state: state,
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
        resource_type: "Membership",
        resource_id: id,
        user_id: user_id,
        role: role,
        state: state
      }
    )
  end
end
