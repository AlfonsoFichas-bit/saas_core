require "test_helper"

class ProjectTest < ActiveSupport::TestCase
  test "debe guardar proyecto con nombre y organización válidos" do
    org = create(:organization)
    project = build(:project, organization: org)
    assert project.save
  end

  test "no debe guardar proyecto sin nombre" do
    org = create(:organization)
    project = build(:project, organization: org, name: nil)
    assert_not project.save
    assert_includes project.errors.full_messages, "Name can't be blank"
  end

  test "no debe guardar proyecto sin organización" do
    project = build(:project, organization: nil)
    assert_not project.save
  end

  test "status debe ser active o archived" do
    org = create(:organization)
    project = build(:project, organization: org, status: "invalido")
    assert_not project.save
    assert_includes project.errors[:status], "is not included in the list"
  end

  test "soft_delete! marca deleted_at y active? devuelve false" do
    org = create(:organization)
    project = create(:project, organization: org)
    assert project.active?

    project.soft_delete!
    assert_not project.active?
    assert_not_nil project.deleted_at
  end

  test "scope not_deleted excluye proyectos soft-deleted" do
    org = create(:organization)
    create(:project, organization: org, name: "Activo")
    create(:project, organization: org, name: "Borrado").soft_delete!

    assert_equal 1, org.projects.not_deleted.count
    assert_equal "Activo", org.projects.not_deleted.first.name
  end
end
