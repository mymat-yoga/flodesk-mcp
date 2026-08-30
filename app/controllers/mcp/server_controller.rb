module Mcp
  # The MCP endpoint. Stateless by design: every JSON-RPC call carries its own
  # identity in the Authorization header, so nothing is held between requests
  # and the app scales horizontally without shared session state.
  class ServerController < ActionController::API
    include McpAuthorization

    before_action :require_scope_for_tool

    def create
      server = ::MCP::Server.new(
        name: "flodesk",
        title: "Flodesk",
        version: FlodeskMcp::MCP_VERSION,
        instructions: "Read and manage Flodesk subscribers, segments and workflows.",
        tools: Tools.all,
        server_context: {
          user_id: access_token.resource_owner_id,
          scopes: token_scopes
        },
      )

      transport = ::MCP::Server::Transports::StreamableHTTPTransport.new(
        server, stateless: true, allowed_hosts: Rails.application.config.x.mcp_allowed_hosts
      )
      status, headers, body = transport.handle_request(request)

      headers.each { |k, v| response.set_header(k, v) }
      render(json: body.first, status: status)
    end

    private

    # Scope is enforced before the tool runs, so an under-scoped call gets a
    # protocol-level 403 the client can act on rather than a tool error.
    def require_scope_for_tool
      return true unless params[:method] == "tools/call"

      tool = Tools.find(params.dig(:params, :name))
      return true if tool.nil? || token_scopes.include?(tool.required_scope)

      challenge_insufficient_scope(tool.required_scope)
    end
  end
end
