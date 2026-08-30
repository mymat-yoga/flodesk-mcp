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
    # TODO(jim): implement the verification policy.
  end

  private

  attr_reader :account
end
