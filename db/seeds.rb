# This file should ensure the existence of records required to run the application in every environment (production,
# development, test). The code here should be idempotent so that it can be executed at any point in every environment.
# The data can then be loaded with the bin/rails db:seed command (or created alongside the database with db:setup).
#
# Example:
#
#   ["Action", "Comedy", "Drama", "Horror"].each do |genre_name|
#     MovieGenre.find_or_create_by!(name: genre_name)
#   end

# --- Usuarios de desarrollo ---
admin = User.find_or_create_by!(email: "admin@example.com") do |u|
  u.password = "AdminPassword123!"
  u.password_confirmation = "AdminPassword123!"
  u.email_verified = true
end

miembro = User.find_or_create_by!(email: "miembro@example.com") do |u|
  u.password = "MiembroPassword123!"
  u.password_confirmation = "MiembroPassword123!"
  u.email_verified = true
end

# --- Organizaciones ---
org1 = Organization.find_or_create_by!(slug: "mi-empresa") do |o|
  o.name = "Mi Empresa"
  o.timezone = "America/Buenos_Aires"
end

org2 = Organization.find_or_create_by!(slug: "otra-org") do |o|
  o.name = "Otra Organización"
  o.timezone = "America/Mexico_City"
end

# --- Membresías ---
Membership.find_or_create_by!(user: admin, organization: org1) do |m|
  m.role = "owner"
  m.state = "active"
end

Membership.find_or_create_by!(user: miembro, organization: org1) do |m|
  m.role = "member"
  m.state = "active"
end

Membership.find_or_create_by!(user: admin, organization: org2) do |m|
  m.role = "member"
  m.state = "active"
end

# --- Configuración por organización (defaults) ---
OrganizationSetting::CATALOG.each do |key, config|
  org1.settings.find_or_create_by!(key: key) do |s|
    s.value = config[:default].respond_to?(:call) ? config[:default].call(org1) : config[:default]
    s.value_type = config[:type]
  end

  org2.settings.find_or_create_by!(key: key) do |s|
    s.value = config[:default].respond_to?(:call) ? config[:default].call(org2) : config[:default]
    s.value_type = config[:type]
  end
end

puts "Seeds cargados:"
puts "  - Admin: admin@example.com / AdminPassword123! (owner, org: Mi Empresa)"
puts "  - Miembro: miembro@example.com / MiembroPassword123! (member, org: Mi Empresa)"
puts "  - Org 1: Mi Empresa (mi-empresa)"
puts "  - Org 2: Otra Organización (otra-org)"
