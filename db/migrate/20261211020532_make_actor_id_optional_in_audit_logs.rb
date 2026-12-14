class MakeActorIdOptionalInAuditLogs < ActiveRecord::Migration[8.1]
  def change
    change_column_null :audit_logs, :actor_id, true
  end
end
