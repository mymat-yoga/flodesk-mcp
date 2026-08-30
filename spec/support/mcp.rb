module McpHelpers
  MCP_HEADERS = {
    "CONTENT_TYPE" => "application/json",
    "HTTP_ACCEPT" => "application/json, text/event-stream"
  }.freeze

  def oauth_application
    @oauth_application ||= Doorkeeper::Application.create!(
      name: "Test client", redirect_uri: "https://client.test/cb",
      scopes: "flodesk:read flodesk:write", confidential: false,
    )
  end

  def access_token_for(user, scopes: "flodesk:read", resource: "http://www.example.com/mcp")
    Doorkeeper::AccessToken.create!(
      resource_owner_id: user.id, application: oauth_application,
      scopes: scopes, resource: resource, expires_in: 1.hour,
    )
  end

  def mcp_call(method, params = {}, token: nil, id: 1)
    headers = MCP_HEADERS.dup
    headers["HTTP_AUTHORIZATION"] = "Bearer #{token.token}" if token
    post("/mcp", params: { jsonrpc: "2.0", id: id, method: method, params: params }.to_json, headers: headers)
  end

  def mcp_body = JSON.parse(response.body)

  def mcp_result = mcp_body["result"]

  # Tool errors come back as a successful JSON-RPC response with isError set,
  # not as a transport-level failure.
  def mcp_tool_text
    Array(mcp_result&.dig("content")).filter_map { |c| c["text"] }.join("\n")
  end
end

RSpec.configure { |c| c.include McpHelpers }
