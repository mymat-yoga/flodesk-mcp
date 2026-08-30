require "rails_helper"

RSpec.describe "MCP authorization" do
  let(:user) { User.create!(google_uid: "u1", email: "ada@example.com") }

  describe "without a token" do
    before { mcp_call("tools/list") }

    it "returns 401" do
      expect(response).to have_http_status(:unauthorized)
    end

    # This header is what bootstraps the client's entire discovery flow.
    it "points the client at the protected resource metadata" do
      expect(response.headers["WWW-Authenticate"])
        .to include('resource_metadata="http://www.example.com/.well-known/oauth-protected-resource"')
    end

    it "advertises the scope needed" do
      expect(response.headers["WWW-Authenticate"]).to include('scope="flodesk:read"')
    end
  end

  it "rejects a token it never issued" do
    mcp_call("tools/list", token: instance_double(Doorkeeper::AccessToken, token: "made-up"))

    expect(response).to have_http_status(:unauthorized)
  end

  it "rejects an expired token" do
    token = access_token_for(user)
    token.update!(created_at: 2.hours.ago, expires_in: 60)

    mcp_call("tools/list", token: token)

    expect(response).to have_http_status(:unauthorized)
  end

  it "rejects a revoked token" do
    token = access_token_for(user)
    token.update!(revoked_at: Time.current)

    mcp_call("tools/list", token: token)

    expect(response).to have_http_status(:unauthorized)
  end

  # RFC 8707 audience binding. A validly signed token minted for a different
  # MCP server must not be usable here; this is the confused-deputy defence.
  it "rejects a token minted for a different resource" do
    token = access_token_for(user, resource: "https://other-mcp.example.com/mcp")

    mcp_call("tools/list", token: token)

    expect(response).to have_http_status(:unauthorized)
    expect(response.headers["WWW-Authenticate"]).to include("invalid_token")
  end

  it "accepts a token bound to this server" do
    mcp_call("tools/list", token: access_token_for(user))

    expect(response).to have_http_status(:ok)
    expect(mcp_result["tools"]).to be_an(Array)
  end

  describe "scope enforcement" do
    it "allows a read tool with a read token" do
      user.flodesk_accounts.create!(nickname: "Main", api_key: "fd_live_abcd1234")

      mcp_call("tools/call", { name: "list_accounts", arguments: {} }, token: access_token_for(user))

      expect(response).to have_http_status(:ok)
      expect(mcp_tool_text).to include("Main")
    end

    it "returns 403 insufficient_scope when a read token calls a write tool" do
      user.flodesk_accounts.create!(nickname: "Main", api_key: "fd_live_abcd1234")

      mcp_call(
        "tools/call",
        { name: "upsert_subscriber", arguments: { email: "x@example.com" } },
        token: access_token_for(user),
      )

      expect(response).to have_http_status(:forbidden)
      expect(response.headers["WWW-Authenticate"]).to include('error="insufficient_scope"')
      expect(response.headers["WWW-Authenticate"]).to include('scope="flodesk:write"')
    end
  end
  # Scope is enforced by reading the method and tool name off a single JSON-RPC
  # request. A batched body would sidestep that, so the transport must keep
  # refusing batches. This guards the assumption, not the SDK.
  describe "batched requests" do
    it "refuses a batched body rather than skipping the scope check" do
      user.flodesk_accounts.create!(nickname: "Main", api_key: "fd_live_abcd1234")
      batch = [
        { jsonrpc: "2.0", id: 1, method: "tools/call",
          params: { name: "upsert_subscriber", arguments: { email: "sneaky@example.com" } } }
      ].to_json

      post("/mcp", params: batch, headers: McpHelpers::MCP_HEADERS.merge(
        "HTTP_AUTHORIZATION" => "Bearer #{access_token_for(user).token}",
      ))

      expect(response).to have_http_status(:bad_request)
      expect(WebMock).not_to have_requested(:post, %r{/subscribers})
    end
  end
end
