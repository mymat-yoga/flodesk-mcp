module Tools
  # Base for every tool. Owns the three cross-cutting concerns - scope,
  # account resolution and error translation - so each tool stays small.
  #
  # Tools never see the HTTP request and never hold a client. They receive an
  # identity in server_context and ask for a client, which keeps the decrypted
  # API key's lifetime as short as possible and makes tools unit-testable with
  # no OAuth machinery.
  class ApplicationTool < ::MCP::Tool
    class << self
      def required_scope = McpAuthorization::READ_SCOPE

      # Yields a Flodesk client and the resolved account, translating every
      # failure into a tool-level error the model can act on.
      def with_account(server_context, account_name)
        resolution = AccountResolver.new(server_context[:user_id]).resolve(account_name)
        account = resolution.account

        return needs_confirmation(account) if resolution.fuzzy && !confirmed?(server_context)

        client = Flodesk::Client.new(api_key: account.api_key, app_name: FlodeskMcp::FLODESK_APP_NAME)
        yield client, account
      rescue AccountResolver::Error => e
        error(e.message)
      rescue Flodesk::AuthenticationError
        # The key stopped working mid-session. Revoke so the next call fails
        # fast with the same clear message instead of hitting Flodesk again.
        account&.update(revoked_at: Time.current)
        error("Flodesk rejected the credentials for #{label(account)}. Reconnect it before retrying.")
      rescue Flodesk::RateLimitError
        error("Flodesk is rate limiting requests for #{label(account)}. Wait a moment and retry.")
      rescue Flodesk::Error
        error("Could not reach Flodesk for #{label(account)}. Try again shortly.")
      end

      def text(string) = ::MCP::Tool::Response.new([ { type: "text", text: string } ])

      def error(string) = ::MCP::Tool::Response.new([ { type: "text", text: string } ], error: true)

      # Never includes the key itself.
      def label(account)
        return "the account" if account.nil?

        "'#{account.nickname}' (••••#{account.api_key_last4})"
      end

      def confirmed?(server_context) = server_context[:confirmed].present?

      def needs_confirmation(account)
        error("Did you mean #{label(account)}? Re-run with the exact nickname to confirm.")
      end

      # Annotation defaults in the SDK are pessimistic (destructive_hint: true),
      # so read tools must say so explicitly or they are advertised as unsafe.
      def read_only!
        annotations(read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: true)
      end

      def account_argument
        { account: { type: "string", description: "Nickname of the Flodesk account. Omitted uses the default." } }
      end
    end
  end
end
