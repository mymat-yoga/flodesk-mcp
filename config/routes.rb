Rails.application.routes.draw do
  root "home#index"

  # OmniAuth request phase is POST-only (see config/initializers/omniauth.rb).
  # Google returns to the callback with a GET.
  match "/auth/:provider/callback", to: "sessions#create", via: %i[get post]
  get    "/auth/failure", to: "sessions#failure"
  delete "/session",      to: "sessions#destroy"

  resources :accounts, only: %i[index create destroy] do
    member { patch :make_default }
  end

  get "up" => "rails/health#show", as: :rails_health_check
end
