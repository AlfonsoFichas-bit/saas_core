class ProjectsController < ApplicationController
  before_action :set_project, only: [:show, :update, :destroy]
  before_action :ensure_membership, only: [:show, :update, :destroy]
  before_action :ensure_owner_or_admin, only: [:create, :update, :destroy]

  def index
    projects = current_user.organizations.active.find_by(id: Current.organization.id)&.projects&.not_deleted || Project.none
    render json: projects.map { |p| project_summary(p) }
  end

  def show
    render json: project_detail(@project)
  end

  def create
    project = Current.organization.projects.new(project_params)

    if project.save
      render json: project_detail(project), status: :created
    else
      render json: { errors: project.errors.full_messages }, status: :unprocessable_entity
    end
  end

  def update
    if @project.update(project_params)
      render json: project_detail(@project)
    else
      render json: { errors: @project.errors.full_messages }, status: :unprocessable_entity
    end
  end

  def destroy
    @project.soft_delete!
    head :no_content
  end

  private

  def set_project
    @project = Current.organization.projects.find_by(id: params[:id])
    render json: { error: "proyecto no encontrado" }, status: :not_found unless @project
  end

  def ensure_membership
    membership = current_user.memberships.active.find_by(organization: Current.organization)
    render json: { error: "no perteneces a esta organización" }, status: :forbidden unless membership
  end

  def ensure_owner_or_admin
    membership = current_user.memberships.active.find_by(organization: Current.organization, role: %w[owner admin])
    render json: { error: "se requiere ser admin o owner" }, status: :forbidden unless membership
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
