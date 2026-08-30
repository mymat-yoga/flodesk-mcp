module Oauth
  # Discovery documents. Both are public by definition: a client reads them
  # before it has any credentials.
  class MetadataController < ActionController::API
    SCOPES = %w[flodesk:read flodesk:write].freeze

    # RFC 9728. The MCP spec makes this a MUST for the resource server.
    def protected_resource
      render(json: {
        resource: mcp_resource_uri,
        authorization_servers: [ issuer ],
        scopes_supported: SCOPES,
        bearer_methods_supported: [ "header" ]
      })
    end

    # RFC 8414.
    def authorization_server
      render(json: {
        issuer: issuer,
        authorization_endpoint: "#{issuer}/oauth/authorize",
        token_endpoint: "#{issuer}/oauth/token",
        registration_endpoint: "#{issuer}/oauth/register",
        scopes_supported: SCOPES,
        response_types_supported: [ "code" ],
        grant_types_supported: %w[authorization_code refresh_token],
        token_endpoint_auth_methods_supported: %w[none client_secret_basic client_secret_post],
        code_challenge_methods_supported: [ "S256" ]
      })
    end

    private

    def issuer = request.base_url

    # RFC 8707 canonical URI: no fragment, and no trailing slash.
    def mcp_resource_uri = "#{issuer}/mcp"
  end
end
