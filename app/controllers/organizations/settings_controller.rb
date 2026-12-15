# frozen_string_literal: true

class Organizations::SettingsController < ApplicationController
  before_action :set_organization, only: [:index, :show, :update, :reset]
  before_action :ensure_membership, only: [:index, :show, :update, :reset]
  before_action :ensure_owner_or_admin, only: [:update, :reset]
  before_action :set_setting, only: [:show, :update, :reset]
  before_action :ensure_can_read_setting, only: [:show]

  def index
    OrganizationSetting::CATALOG.each_key do |key|
      OrganizationSetting.get(@organization, key)
    end

    settings = @organization.settings.active.includes(:organization)
    settings = settings.reject(&:secret?) unless @current_membership.admin?
    render json: settings.map { |s| setting_summary(s) }
  end

  def show
    render json: setting_detail(@setting)
  end

  def update
    unless OrganizationSetting::CATALOG.key?(@setting.key)
      render_error("setting no encontrado en catálogo", status: :not_found, code: "setting_not_found")
      return
    end

    expected_type = OrganizationSetting::CATALOG[@setting.key][:type]
    raw_value = params[:value]

    coerced = coerce_and_validate(raw_value, expected_type)
    return if performed?

    @setting.assign_attributes(value: serialized_value(coerced, expected_type), value_type: expected_type)
    if @setting.save
      render json: setting_detail(@setting)
    else
      render_validation_errors(@setting)
    end
  end

  def reset
    default_val = OrganizationSetting.default_for(@setting.key, @organization)

    if default_val.nil?
      @setting.destroy!
      head :no_content
    else
      expected_type = OrganizationSetting::CATALOG[@setting.key][:type]
      @setting.update!(value: serialized_value(default_val, expected_type))
      render json: setting_detail(@setting.reload)
    end
  end

  private

  def set_organization
    org_id = params[:organization_id] || params[:id]
    @organization = Organization.active.find_by(id: org_id)
    return if @organization

    render_error("organización no encontrada", status: :not_found, code: "organization_not_found")
  end

  def ensure_membership
    @current_membership = current_user.memberships.active.find_by(organization: @organization)
    return if @current_membership

    render_error("no perteneces a esta organización", status: :forbidden, code: "organization_forbidden")
  end

  def ensure_owner_or_admin
    return if @current_membership&.admin?

    render_error("se requiere ser admin o owner", status: :forbidden, code: "admin_required")
  end

  def set_setting
    key = (params[:id] || params[:key]).to_s
    @setting = @organization.settings.active.find_by(key: key)

    if @setting.nil? && action_name == "update" && OrganizationSetting::CATALOG.key?(key)
      @setting = @organization.settings.build(key: key, value_type: OrganizationSetting::CATALOG[key][:type])
    end

    return if @setting

    render_error("setting no encontrado", status: :not_found, code: "setting_not_found")
  end

  def ensure_can_read_setting
    return unless @setting.secret?
    return if @current_membership&.admin?

    render_error("se requiere ser admin o owner", status: :forbidden, code: "admin_required")
  end

  def coerce_and_validate(raw, expected_type)
    case expected_type
    when "boolean"
      case raw
      when true, false then raw
      when "true", "1", 1 then true
      when "false", "0", 0 then false
      else
        render_error("valor debe ser boolean", status: :unprocessable_entity, code: "invalid_type")
        nil
      end
    when "integer"
      raw.to_i
    when "float"
      raw.to_f
    when "json"
      begin
        raw.is_a?(String) ? JSON.parse(raw) : raw
      rescue JSON::ParserError
        render_error("JSON inválido", status: :unprocessable_entity, code: "invalid_json")
        nil
      end
    else
      raw.to_s
    end
  end

  def display_value(setting)
    return setting.value.present? ? "••••••••" : nil if setting.secret?

    setting.typed_value
  end

  def setting_summary(setting)
    {
      key: setting.key,
      value: display_value(setting),
      value_type: setting.value_type,
      secret: setting.secret?,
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

  def serialized_value(value, value_type)
    case value_type
    when "json"
      value.is_a?(String) ? value : value.to_json
    else
      value.to_s
    end
  end
end