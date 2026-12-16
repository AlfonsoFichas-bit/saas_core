Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Defines the root path route ("/")
  # root "posts#index"

  # Auth endpoints (JWT-based)
  namespace :auth do
    get "me", to: "me#show"
    post "login", to: "sessions#login"
    post "refresh", to: "sessions#refresh"
    delete "logout", to: "sessions#logout"
    post "register", to: "registrations#create"
    post "forgot_password", to: "passwords#forgot"
    post "reset_password", to: "passwords#reset"
    patch "password", to: "passwords#update"
    post "verify_email", to: "verifications#verify", as: :verify_email
    post "resend_verification", to: "verifications#resend"
    post "unlock_account", to: "unlocks#unlock"
  end

  # Organizaciones
  resources :organizations, only: [:index, :show, :create, :update, :destroy] do
    post "switch", on: :member
    resources :memberships, only: [:index, :update, :destroy], controller: "organizations/memberships"
    post "leave", to: "organizations/memberships#leave", on: :member
    post "transfer_ownership", to: "organizations/memberships#transfer_ownership", on: :member
    resources :invitations, only: [:index, :create, :destroy], controller: "organizations/invitations"
    resources :audit_logs, only: [:index], controller: "organizations/audit_logs"
    resources :settings, only: [:index, :show, :update], controller: "organizations/settings" do
      post "reset", on: :member
    end
  end

  # Aceptar invitación por token (pública, requiere auth si el usuario ya existe)
  post "invitations/:token/accept", to: "organizations/invitations#accept", as: :accept_invitation

  # Proyectos (módulo de producto, aislamiento por organización activa)
  resources :projects, only: [:index, :show, :create, :update, :destroy]
end
