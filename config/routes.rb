Rails.application.routes.draw do
  # Applications are created only through RFC 7591 dynamic registration, so
  # the built-in admin UI is attack surface with no legitimate user. Removing
  # the routes is stronger than relying on Doorkeeper's default authenticator.
  use_doorkeeper do
    skip_controllers :applications, :authorized_applications
  end

  # Discovery documents. Public by definition: clients read them before they
  # hold any credentials.
  get "/.well-known/oauth-protected-resource",
    to: "oauth/metadata#protected_resource"
  get "/.well-known/oauth-authorization-server",
    to: "oauth/metadata#authorization_server"

  post "/oauth/register", to: "oauth/registrations#create"

  # The MCP endpoint. Stateless, so every call carries its own identity and
  # only POST is meaningful.
  post "/mcp", to: "mcp/server#create"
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
