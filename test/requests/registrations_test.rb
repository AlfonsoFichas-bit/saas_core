require "test_helper"

class RegistrationsTest < ActionDispatch::IntegrationTest
  test "registro exitoso crea usuario" do
    assert_difference "User.count", 1 do
      post auth_register_path, params: { email: "nuevo@ejemplo.com", password: "TestPassword123!" }, as: :json
    end

    assert_response :created
    json = response.parsed_body
    assert_equal "nuevo@ejemplo.com", json["email"]
    assert_not_nil json["user_id"]
  end

  test "registro con email duplicado devuelve 422" do
    create(:user, email: "duplicado@ejemplo.com", password: "TestPassword123!", email_verified: true)

    post auth_register_path, params: { email: "duplicado@ejemplo.com", password: "TestPassword123!" }, as: :json

    assert_response :unprocessable_entity
    assert_includes response.parsed_body["errors"], "Email has already been taken"
  end

  test "registro sin contraseña devuelve 422" do
    post auth_register_path, params: { email: "sinpass@ejemplo.com" }, as: :json

    assert_response :unprocessable_entity
  end
end
