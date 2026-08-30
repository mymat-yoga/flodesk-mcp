OmniAuth.config.test_mode = true
# Fail loudly in specs instead of redirecting, so a broken callback surfaces.
OmniAuth.config.on_failure = proc { |env| SessionsController.action(:failure).call(env) }

# Builds an OmniAuth auth hash shaped like the one omniauth-google-oauth2
# returns, so specs exercise the real parsing path.
module OmniAuthHelpers
  def google_auth_hash(uid: "108120121212121212121", email: "ada@example.com",
                       name: "Ada Lovelace", image: "https://lh3.google.com/ada.jpg")
    OmniAuth::AuthHash.new(
      provider: "google_oauth2",
      uid: uid,
      info: { email: email, name: name, image: image },
    )
  end

  def stub_google_auth(**)
    OmniAuth.config.mock_auth[:google_oauth2] = google_auth_hash(**)
  end

  # The flow is a two-hop redirect: request phase -> callback -> /accounts.
  def sign_in_via_google(**)
    stub_google_auth(**)
    post "/auth/google_oauth2"
    follow_redirect! while response.redirect?
  end
end

RSpec.configure do |config|
  config.include OmniAuthHelpers

  config.after do
    OmniAuth.config.mock_auth[:google_oauth2] = nil
  end
end
