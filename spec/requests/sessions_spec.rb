require "rails_helper"

RSpec.describe "Sessions" do
  describe "signing in with Google" do
    it "creates a user and starts a session" do
      expect { sign_in_via_google }.to change(User, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(User.last.email).to eq("ada@example.com")
    end

    it "reuses the existing user on a second sign-in" do
      sign_in_via_google
      expect { sign_in_via_google }.not_to change(User, :count)
    end

    # The request phase must reject GET. omniauth-rails_csrf_protection enforces
    # this; without it a third-party page could silently sign a visitor in.
    it "refuses a GET to the request phase" do
      stub_google_auth

      expect { get "/auth/google_oauth2" }.not_to change(User, :count)

      expect(response).not_to have_http_status(:found)
      expect(cookies[:session_id]).to be_blank
    end

    it "does not create a user when Google reports a failure" do
      OmniAuth.config.mock_auth[:google_oauth2] = :invalid_credentials

      expect { post "/auth/google_oauth2"; follow_redirect! }.not_to change(User, :count)
    end
  end

  describe "signing out" do
    it "ends the session so protected pages are no longer reachable" do
      sign_in_via_google
      delete "/session"

      get "/accounts"
      expect(response).to redirect_to("/")
    end
  end
end
