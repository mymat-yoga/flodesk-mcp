# Confirms that a stored Flodesk API key actually works, and records the
# outcome on the account.
#
# Called in two situations:
#   1. When a user first connects a key (or rotates it) in the web UI.
#   2. When an MCP tool call gets a 401 back from Flodesk mid-session,
#      meaning the key was revoked or rotated on Flodesk's side.
#
# The account carries two timestamps this writes to:
#   verified_at - last time a live call succeeded
#   revoked_at  - set when Flodesk rejects the credentials, which removes the
#                 account from FlodeskAccount.active and therefore from every
#                 tool call until the user reconnects
#
# NOTE: per the PII rule, nothing here may log or return the API key. Use
# account.api_key_last4 to identify the account in any message.
class FlodeskKeyVerifier
  Result = Data.define(:ok, :message)

  APP_NAME = "Flodesk MCP (flodesk-mcp)".freeze

  def initialize(account)
    @account = account
  end

  # Makes a live call to Flodesk and records the outcome.
  # Returns a Result. Must not raise for ordinary API failures.
  #
  # A client is available as:
  #   Flodesk::Client.new(api_key: @account.api_key, app_name: APP_NAME)
  #
  # Errors that can come back (all subclasses of Flodesk::Error):
  #   Flodesk::AuthenticationError - key is wrong or revoked
  #   Flodesk::RateLimitError      - too many requests right now
  #   Flodesk::ServerError         - Flodesk is having problems
  #   Flodesk::Error               - anything else
  def call
    client.segments.list(per_page: 1)
    account.update!(verified_at: Time.current, revoked_at: nil)
    Result.new(ok: true, message: "Connected to Flodesk as #{label}.")
  rescue Flodesk::AuthenticationError
    # The only error that says anything about the key itself.
    account.update!(revoked_at: Time.current)
    Result.new(ok: false, message: "Flodesk rejected the credentials for #{label}. Reconnect the account.")
  rescue Flodesk::RateLimitError
    Result.new(ok: false, message: "Flodesk is rate limiting requests for #{label}. Try again shortly.")
  rescue Flodesk::Error
    # Server errors, timeouts and connection failures say nothing about whether
    # the key is valid, so the account is left active.
    Result.new(ok: false, message: "Could not reach Flodesk to verify #{label}. Try again shortly.")
  end

  private

  attr_reader :account

  # Identifies the account without ever handling the key itself.
  def label = "'#{account.nickname}' (\u2022\u2022\u2022\u2022#{account.api_key_last4})"

  # A health check must not retry. The client defaults to 2 retries with
  # backoff, which would hang the request for the same answer.
  def client
    Flodesk::Client.new(api_key: account.api_key, app_name: APP_NAME, max_retries: 0)
  end
end
