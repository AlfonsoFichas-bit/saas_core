# frozen_string_literal: true

# Seeds de desarrollo — bloqueados fuera de desarrollo para evitar cuentas por defecto en producción.
unless Rails.env.development? || ENV["ALLOW_DEV_SEEDS"] == "true"
  puts "Saltando seeds de desarrollo en entorno #{Rails.env}."
  return
end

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

# --- Configuración por organización (defaults del catálogo) ---
[org1, org2].each do |org|
  OrganizationSetting::CATALOG.each_key do |key|
    OrganizationSetting.get(org, key)
  end
end

puts "Seeds de desarrollo cargados (admin@example.com / miembro@example.com)."
