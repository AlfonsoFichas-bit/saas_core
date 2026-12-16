# frozen_string_literal: true

class ProjectsController < ApplicationController
  include Paginatable

  before_action :require_current_organization
  before_action :ensure_membership
  before_action :ensure_owner_or_admin, only: [:create, :update, :destroy]
  before_action :set_project, only: [:show, :update, :destroy]

  def index
    projects, _meta = paginate(Current.organization.projects.not_deleted.order(created_at: :desc, id: :desc))
    render json: projects.map { |p| project_summary(p) }
  end

  def show
    render json: project_detail(@project)
  end

  def create
    unless Current.organization.within_limit?(:max_projects, Current.organization.projects.not_deleted.count)
      render_error("se alcanzó el límite de proyectos del plan actual", status: :forbidden, code: "plan_limit_exceeded")
      return
    end

    project = Current.organization.projects.new(project_params)

    if project.save
      render json: project_detail(project), status: :created
    else
      render_validation_errors(project)
    end
  end

  def update
    if @project.update(project_params)
      render json: project_detail(@project)
    else
      render_validation_errors(@project)
    end
  end

  def destroy
    @project.soft_delete!
    head :no_content
  end

  private

  def set_project
    @project = Current.organization.projects.not_deleted.find_by(id: params[:id])
    return if @project

    render_error("proyecto no encontrado", status: :not_found, code: "project_not_found")
  end

  def ensure_membership
    @current_membership = current_user.memberships.active.find_by(organization: Current.organization)
    return if @current_membership

    render_error("no perteneces a esta organización", status: :forbidden, code: "organization_forbidden")
  end

  def ensure_owner_or_admin
    permission = case action_name
    when "create" then "projects:create"
    when "update" then "projects:update"
    when "destroy" then "projects:delete"
    else "projects:read"
    end

    authorize!(permission)
  end

  def project_params
    params.permit(:name, :description, :status)
  end

  def project_summary(project)
    {
      id: project.id,
      name: project.name,
      status: project.status,
      organization_id: project.organization_id,
      created_at: project.created_at
    }
  end

  def project_detail(project)
    {
      id: project.id,
      name: project.name,
      description: project.description,
      status: project.status,
      organization_id: project.organization_id,
      created_at: project.created_at,
      updated_at: project.updated_at
    }
  end
end
