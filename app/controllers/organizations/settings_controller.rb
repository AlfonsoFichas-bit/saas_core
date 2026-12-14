class Organizations::SettingsController < ApplicationController
  before_action :set_organization, only: [:index, :show, :update, :reset]
  before_action :ensure_membership, only: [:index, :show, :update, :reset]
  before_action :ensure_owner_or_admin, only: [:update, :reset]
  before_action :set_setting, only: [:show, :update, :reset]

  def index
    # Poblar settings con defaults del catálogo si no existen
    OrganizationSetting::CATALOG.each_key do |key|
      OrganizationSetting.get(Current.organization, key)
    end

    settings = Current.organization.settings.active.includes(:organization)
    render json: settings.map { |s| setting_summary(s) }
  end

  def show
    render json: setting_detail(@setting)
  end

  def update
    unless OrganizationSetting::CATALOG.key?(@setting.key)
      render json: { error: "setting no encontrado en catálogo" }, status: :not_found
      return
    end

    expected_type = OrganizationSetting::CATALOG[@setting.key][:type]
    raw_value = params[:value]

    # Coaccionar y validar tipo
    coerced = coerce_and_validate(raw_value, expected_type)
    return if performed?

    if @setting.update(value: serialized_value(coerced, expected_type), value_type: expected_type)
      render json: setting_detail(@setting)
    else
      render json: { errors: @setting.errors.full_messages }, status: :unprocessable_entity
    end
  end

  def reset
    default_val = OrganizationSetting.default_for(@setting.key, Current.organization)

    if default_val.nil?
      @setting.destroy
      head :no_content
    else
      @setting.update!(value: default_val.to_s)
      render json: setting_detail(@setting.reload)
    end
  end

  private

  def set_organization
    org_id = params[:organization_id] || params[:id]
    @organization = Organization.active.find_by(id: org_id)
    render json: { error: "organización no encontrada" }, status: :not_found unless @organization
  end

  def ensure_membership
    membership = current_user.memberships.active.find_by(organization: @organization)
    render json: { error: "no perteneces a esta organización" }, status: :forbidden unless membership
  end

  def ensure_owner_or_admin
    membership = current_user.memberships.active.find_by(organization: @organization, role: %w[owner admin])
    render json: { error: "se requiere ser admin o owner" }, status: :forbidden unless membership
  end

  def set_setting
    @setting = Current.organization.settings.active.find_by(key: params[:id] || params[:key])
    render json: { error: "setting no encontrado" }, status: :not_found unless @setting
  end

  def coerce_and_validate(raw, expected_type)
    case expected_type
    when "boolean"
      case raw
      when true, false then raw
      when "true", "1", 1 then true
      when "false", "0", 0 then false
      else
        render json: { error: "valor debe ser boolean" }, status: :unprocessable_entity
        return
      end
    when "integer"
      raw.to_i
    when "float"
      raw.to_f
    when "json"
      begin
        raw.is_a?(String) ? JSON.parse(raw) : raw
      rescue JSON::ParserError
        render json: { error: "JSON inválido" }, status: :unprocessable_entity
        return
      end
    else
      raw.to_s
    end
  end

  def setting_summary(setting)
    {
      key: setting.key,
      value: setting.typed_value,
      value_type: setting.value_type,
      default: OrganizationSetting.default_for(setting.key, setting.organization),
      required: OrganizationSetting::CATALOG[setting.key][:required],
      description: OrganizationSetting::CATALOG[setting.key][:description]
    }
  end

  def setting_detail(setting)
    setting_summary(setting).merge(
      organization_id: setting.organization_id,
      created_at: setting.created_at,
      updated_at: setting.updated_at
    )
  end

  private

  def serialized_value(value, value_type)
    case value_type
    when "json"
      value.is_a?(String) ? value : value.to_json
    else
      value.to_s
    end
  end
end