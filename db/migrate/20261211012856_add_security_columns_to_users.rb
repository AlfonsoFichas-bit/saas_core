class AddSecurityColumnsToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :email_verified, :boolean, default: false, null: false
    add_column :users, :email_verification_token, :string
    add_column :users, :email_verification_sent_at, :datetime
    add_column :users, :password_reset_token, :string
    add_column :users, :password_reset_sent_at, :datetime
    add_column :users, :failed_login_attempts, :integer, default: 0, null: false
    add_column :users, :locked_at, :datetime
    add_column :users, :unlock_token, :string
    add_column :users, :unlock_sent_at, :datetime
    add_column :users, :last_password_change_at, :datetime
  end
end
