require "rails_helper"

RSpec.describe "OAuth discovery" do
  def json = JSON.parse(response.body)

  # RFC 9728. The MCP spec makes this a MUST for the resource server: it is how
  # a client learns which authorization server to talk to.
  describe "GET /.well-known/oauth-protected-resource" do
    before { get "/.well-known/oauth-protected-resource" }

    it "is public" do
      expect(response).to have_http_status(:ok)
    end

    it "advertises the canonical MCP resource URI without a trailing slash" do
      expect(json["resource"]).to eq("http://www.example.com/mcp")
    end

    it "points at this app as its own authorization server" do
      expect(json["authorization_servers"]).to eq([ "http://www.example.com" ])
    end

    it "lists both scopes and header-based bearer tokens" do
      expect(json["scopes_supported"]).to contain_exactly("flodesk:read", "flodesk:write")
      expect(json["bearer_methods_supported"]).to eq([ "header" ])
    end
  end

  # RFC 8414. The MCP spec requires the authorization server to expose either
  # this or OpenID Connect discovery.
  describe "GET /.well-known/oauth-authorization-server" do
    before { get "/.well-known/oauth-authorization-server" }

    it "is public" do
      expect(response).to have_http_status(:ok)
    end

    it "advertises the endpoints a client needs" do
      expect(json["issuer"]).to eq("http://www.example.com")
      expect(json["authorization_endpoint"]).to eq("http://www.example.com/oauth/authorize")
      expect(json["token_endpoint"]).to eq("http://www.example.com/oauth/token")
      expect(json["registration_endpoint"]).to eq("http://www.example.com/oauth/register")
    end

    # OAuth 2.1 requires PKCE, and "plain" is not acceptable for it.
    it "offers S256 PKCE only" do
      expect(json["code_challenge_methods_supported"]).to eq([ "S256" ])
    end

    it "supports only the authorization code flow with refresh" do
      expect(json["grant_types_supported"]).to contain_exactly("authorization_code", "refresh_token")
      expect(json["response_types_supported"]).to eq([ "code" ])
    end
  end

  # RFC 7591. Deprecated in the current MCP spec in favour of Client ID Metadata
  # Documents, but it is what deployed clients use today.
  describe "POST /oauth/register" do
    let(:params) do
      {
        client_name: "Claude Desktop",
        redirect_uris: [ "https://claude.ai/api/mcp/auth_callback" ],
        grant_types: %w[authorization_code refresh_token],
        token_endpoint_auth_method: "none"
      }
    end

    it "registers a client and returns its id" do
      expect { post("/oauth/register", params: params, as: :json) }
        .to change(Doorkeeper::Application, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(json["client_id"]).to be_present
      expect(json["redirect_uris"]).to eq([ "https://claude.ai/api/mcp/auth_callback" ])
    end

    # A client that cannot keep a secret must not be issued one, or it will be
    # embedded in a distributed binary and leak.
    it "issues no secret to a public client" do
      post("/oauth/register", params: params, as: :json)

      expect(json["client_secret"]).to be_nil
      expect(Doorkeeper::Application.last).not_to be_confidential
    end

    it "rejects a registration with no redirect_uris" do
      post("/oauth/register", params: params.except(:redirect_uris), as: :json)

      expect(response).to have_http_status(:bad_request)
      expect(json["error"]).to eq("invalid_redirect_uri")
    end

    # Redirect URIs must not be attacker-controlled schemes.
    it "rejects a non-https redirect URI" do
      post("/oauth/register", params: params.merge(redirect_uris: [ "http://evil.test/cb" ]), as: :json)

      expect(response).to have_http_status(:bad_request)
    end
    # Registration is unauthenticated by design (RFC 7591), so without a limit
    # anyone can fill the applications table indefinitely.
    it "rate limits repeated registrations from one caller" do
      11.times { post("/oauth/register", params: params, as: :json) }

      expect(response).to have_http_status(:too_many_requests)
    end
  end
end
