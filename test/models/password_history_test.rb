# frozen_string_literal: true

require "test_helper"

class PasswordHistoryTest < ActiveSupport::TestCase
  test "requiere user y password_digest" do
    history = PasswordHistory.new
    assert_not history.valid?
    assert_includes history.errors[:user], "must exist"
    assert_includes history.errors[:password_digest], "can't be blank"
  end

  test "se registra automáticamente al crear y cambiar contraseña de User" do
    user = create(:user, password: "InitialPassword1!", password_confirmation: "InitialPassword1!")
    assert_equal 1, user.password_histories.count

    user.update!(password: "SecondPassword2!", password_confirmation: "SecondPassword2!")
    assert_equal 2, user.password_histories.count
  end

  test "impide reutilizar contraseñas dentro del historial configurado" do
    user = create(:user, password: "PasswordHist1!", password_confirmation: "PasswordHist1!")
    user.update!(password: "PasswordHist2!", password_confirmation: "PasswordHist2!")

    user.password = "PasswordHist1!"
    user.password_confirmation = "PasswordHist1!"
    assert_not user.valid?
    assert_includes user.errors[:password], "no se puede reutilizar una contraseña reciente"

    user.password = "PasswordHist3!"
    user.password_confirmation = "PasswordHist3!"
    assert user.valid?
  end
end
