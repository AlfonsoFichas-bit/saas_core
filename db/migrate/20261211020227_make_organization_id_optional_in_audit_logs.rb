class MakeOrganizationIdOptionalInAuditLogs < ActiveRecord::Migration[8.1]
  def change
    change_column_null :audit_logs, :organization_id, true
  end
end
