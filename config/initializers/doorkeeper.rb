Doorkeeper.configure do
  orm :active_record

  # Bridges the two identity concepts: a human with a Rails session, and an MCP
  # client holding a token on their behalf. Google is the only login, so an
  # unauthenticated resource owner is sent there rather than to a password form.
  resource_owner_authenticator do
    session_record = Session.find_by(id: cookies.signed[:session_id]) if cookies.signed[:session_id].present?

    session_record&.user || begin
      session[:return_to] = request.fullpath
      redirect_to("/", alert: "Sign in to authorize access.")
      nil
    end
  end

  # Reads are the baseline; writes must be asked for explicitly so a client can
  # hold a read-only token and step up only when a mutation is attempted.
  default_scopes  :"flodesk:read"
  optional_scopes :"flodesk:write"

  grant_flows %w[authorization_code]
  use_refresh_token

  # OAuth 2.1 requires PKCE. Public clients such as Claude Desktop have no
  # secret, and "plain" offers no protection, so S256 is the only method.
  force_pkce
  pkce_code_challenge_methods %w[S256]

  # RFC 8707 Resource Indicators. Doorkeeper has no native support, but this
  # hook carries the `resource` parameter from the authorization request onto
  # the grant and then onto the token, where /mcp asserts it names this server.
  custom_access_token_attributes [ :resource ]

  # MCP clients have no need to introspect tokens, and the endpoint would
  # otherwise answer questions about token validity to any caller with one.
  allow_token_introspection false

  access_token_expires_in 1.hour
  authorization_code_expires_in 10.minutes

  # Registration is dynamic, so applications are created without a human owner.
  allow_blank_redirect_uri false

  # Always show the consent screen. Silently re-authorizing would let a client
  # widen its scopes without the user ever seeing it.
  skip_authorization { false }
end
