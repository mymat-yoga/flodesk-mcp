class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[create failure]

  # Google returns to the callback with a GET, so this action is reachable
  # without CSRF protection. That is safe because the auth hash is signed by
  # OmniAuth; the *request* phase is what needs protecting, and
  # omniauth-rails_csrf_protection restricts it to POST.
  def create
    user = User.from_google_auth(request.env.fetch("omniauth.auth"))
    start_new_session_for(user)
    redirect_to(accounts_path, notice: "Signed in as #{user.email}.")
  end

  def failure
    redirect_to(root_path, alert: "Google sign-in was cancelled or failed.")
  end

  def destroy
    terminate_session
    redirect_to(root_path, notice: "Signed out.")
  end
end
