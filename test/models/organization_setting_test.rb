require "test_helper"

class OrganizationSettingTest < ActiveSupport::TestCase
  def setup
    @org = create(:organization)
    @user = create(:user)
    create(:membership, user: @user, organization: @org, role: "owner")
  end

  test "debe guardar setting con key y value_type válidos" do
    setting = build(:organization_setting, organization: @org, key: "timezone", value: "America/Buenos_Aires", value_type: "string")
    assert setting.save
  end

  test "no debe guardar setting sin key" do
    setting = build(:organization_setting, organization: @org, key: nil)
    assert_not setting.save
  end

  test "key debe estar en el catálogo" do
    setting = build(:organization_setting, organization: @org, key: "clave_invalida", value_type: "string")
    assert_not setting.save
    assert_includes setting.errors[:key], "is not included in the list"
  end

  test "value_type debe ser uno de los permitidos" do
    setting = build(:organization_setting, organization: @org, key: "locale", value_type: "invalido")
    assert_not setting.save
    assert_includes setting.errors[:value_type], "is not included in the list"
  end

  test "no permite keys duplicados en la misma organización" do
    create(:organization_setting, organization: @org, key: "locale", value_type: "string")
    duplicate = build(:organization_setting, organization: @org, key: "locale", value_type: "string")
    assert_not duplicate.save
  end

  test "coerce_value convierte boolean correctamente" do
    setting = build(:organization_setting, organization: @org, key: "notifications_email_enabled", value_type: "boolean", value: "true")
    assert_equal true, setting.coerce_value("true")
    assert_equal true, setting.coerce_value(true)
    assert_equal false, setting.coerce_value("false")
    assert_equal false, setting.coerce_value(0)
  end

  test "coerce_value convierte integer" do
    setting = build(:organization_setting, organization: @org, key: "locale", value_type: "integer", value: "42")
    assert_equal 42, setting.coerce_value("42")
  end

  test "coerce_value convierte float" do
    setting = build(:organization_setting, organization: @org, key: "locale", value_type: "float", value: "3.14")
    assert_equal 3.14, setting.coerce_value("3.14")
  end

  test "coerce_value parsea JSON" do
    setting = build(:organization_setting, organization: @org, key: "features_json", value_type: "json", value: '{"modulo": true}')
    result = setting.coerce_value('{"modulo": true}')
    assert_equal({ "modulo" => true }, result)
  end

  test "typed_value devuelve valor tipado" do
    setting = create(:organization_setting, organization: @org, key: "notifications_email_enabled", value_type: "boolean", value: "true")
    assert_equal true, setting.typed_value
  end

  test "default_for devuelve defaults del catálogo" do
    assert_equal "UTC", OrganizationSetting.default_for("timezone")
    assert_equal true, OrganizationSetting.default_for("notifications_email_enabled")
    assert_equal "#2563eb", OrganizationSetting.default_for("branding_primary_color")
  end

  test "get crea setting con default si no existe" do
    assert_nil @org.settings.active.find_by(key: "locale")
    setting = OrganizationSetting.get(@org, "locale")
    assert_not_nil setting
    assert_equal "es", setting.typed_value
  end

  test "get devuelve setting existente" do
    create(:organization_setting, organization: @org, key: "locale", value: "en", value_type: "string")
    setting = OrganizationSetting.get(@org, "locale")
    assert_equal "en", setting.typed_value
  end
end