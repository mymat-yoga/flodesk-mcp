require "rails_helper"

RSpec.describe "Doorkeeper admin surface" do
  # Applications are created only through RFC 7591 dynamic registration, so
  # the built-in admin UI is attack surface with no legitimate user.
  it "does not expose the applications UI" do
    get "/oauth/applications"
    expect(response).not_to have_http_status(:ok)
  end

  it "does not allow creating an application through the admin UI" do
    expect {
      post "/oauth/applications", params: { doorkeeper_application: { name: "x", redirect_uri: "https://x.test/cb" } }
    }.not_to change(Doorkeeper::Application, :count)
  end
end
