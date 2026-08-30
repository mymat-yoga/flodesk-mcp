module Tools
  # Base for every tool. Owns the cross-cutting concerns - scope, account
  # resolution, confirmation and error translation - so each tool stays small.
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

        # A near-miss must never silently act on the wrong client's account.
        return needs_confirmation(account) if resolution.fuzzy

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

      # Gates a write behind server-side approval.
      #
      # An MCP server cannot force a client to prompt - destructiveHint is only
      # a hint - so the first call refuses and returns a token and the second
      # executes. The refusal message is the product: it names the resolved
      # account and last four, which is what a human needs to catch a
      # wrong-tenant write before it happens.
      def with_confirmed_account(server_context, args, preview)
        with_account(server_context, args[:account]) do |client, account|
          operation = {
            user_id: server_context[:user_id], tool: tool_name,
            account_id: account.id, args: args.except(:confirm)
          }

          if ConfirmationToken.consume(args[:confirm], **operation)
            yield(client, account)
          elsif args[:confirm].present?
            stale_confirmation
          else
            token = ConfirmationToken.issue(**operation)
            error("#{preview} in #{label(account)}. Nothing has been changed yet. " \
                  "Re-run with confirm: \"#{token}\" to proceed.")
          end
        end
      end

      def text(string) = ::MCP::Tool::Response.new([ { type: "text", text: string } ])

      def error(string) = ::MCP::Tool::Response.new([ { type: "text", text: string } ], error: true)

      # Never includes the key itself.
      def label(account)
        return "the account" if account.nil?

        "'#{account.nickname}' (••••#{account.api_key_last4})"
      end

      def needs_confirmation(account)
        error("Did you mean #{label(account)}? Re-run with the exact nickname to confirm.")
      end

      def stale_confirmation
        error("That confirmation is no longer valid - it may have been used already, expired, or been " \
              "issued for different details. Re-run without confirm to get a new one.")
      end

      # Annotation defaults in the SDK are pessimistic (destructive_hint: true),
      # so read tools must say so explicitly or they are advertised as unsafe.
      def read_only!
        annotations(read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: true)
      end

      def write!(destructive: false)
        annotations(
          read_only_hint: false, destructive_hint: destructive,
          idempotent_hint: !destructive, open_world_hint: true,
        )
      end

      def account_argument
        { account: { type: "string", description: "Nickname of the Flodesk account. Omitted uses the default." } }
      end

      def confirm_argument
        { confirm: { type: "string", description: "Token from the previous call. Omit to preview the change." } }
      end
    end
  end
end
