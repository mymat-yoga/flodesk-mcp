# The OAuth 2.1 resource-server half of the MCP server.
#
# Three checks, in order: the token exists and is live, it was minted for this
# server (RFC 8707), and it carries the scope the requested tool needs.
module McpAuthorization
  extend ActiveSupport::Concern

  READ_SCOPE  = "flodesk:read".freeze
  WRITE_SCOPE = "flodesk:write".freeze

  included do
    before_action :require_valid_access_token
  end

  private

  def access_token
    @access_token ||= begin
      raw = request.authorization.to_s[/\ABearer (.+)\z/i, 1]
      Doorkeeper::AccessToken.by_token(raw) if raw.present?
    end
  end

  def require_valid_access_token
    return challenge_unauthorized if access_token.blank? || !access_token.accessible?
    return challenge_unauthorized(error: "invalid_token") unless audience_matches?

    true
  end

  # RFC 8707. A validly issued token minted for a different MCP server must not
  # be usable here. Tokens issued before the resource parameter was required
  # carry no audience and are rejected rather than trusted.
  def audience_matches?
    access_token.resource.to_s.chomp("/") == mcp_resource_uri
  end

  def mcp_resource_uri = "#{request.base_url}/mcp"

  def resource_metadata_uri = "#{request.base_url}/.well-known/oauth-protected-resource"

  def challenge_unauthorized(error: nil)
    params = [ %(resource_metadata="#{resource_metadata_uri}"), %(scope="#{READ_SCOPE}") ]
    params.unshift(%(error="#{error}")) if error
    response.set_header("WWW-Authenticate", "Bearer #{params.join(', ')}")
    head(:unauthorized)
  end

  # Per the spec, a single challenge should name every scope the operation
  # needs, so the client can step up once rather than round-tripping per scope.
  def challenge_insufficient_scope(required)
    response.set_header(
      "WWW-Authenticate",
      %(Bearer error="insufficient_scope", scope="#{required}", ) +
        %(resource_metadata="#{resource_metadata_uri}"),
    )
    head(:forbidden)
  end

  def token_scopes = access_token.scopes.to_a
end
