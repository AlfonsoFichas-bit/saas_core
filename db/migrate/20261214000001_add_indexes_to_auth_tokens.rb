# frozen_string_literal: true

class AddIndexesToAuthTokens < ActiveRecord::Migration[8.1]
  def change
    add_index :users, :email_verification_token, unique: true
    add_index :users, :password_reset_token, unique: true
    add_index :users, :unlock_token, unique: true
    add_index :refresh_tokens, :token_digest, unique: true
  end
end
