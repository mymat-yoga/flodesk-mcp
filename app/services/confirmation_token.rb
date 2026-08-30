# Server-side approval for destructive MCP operations.
#
# An MCP server cannot force a client to prompt: `destructiveHint` is only a
# hint and some clients ignore it. So approval is enforced in the protocol we
# control - the first call refuses and returns a token, the second executes.
#
# The token is random and unguessable; what is stored against it is a digest of
# the operation. That binding is what stops a model obtaining approval for one
# write and spending it on another.
class ConfirmationToken
  TTL = 5.minutes
  PREFIX = "cf_".freeze

  class << self
    def issue(**operation)
      token = "#{PREFIX}#{SecureRandom.urlsafe_base64(18)}"
      Rails.cache.write(cache_key(token), fingerprint(**operation), expires_in: TTL)
      token
    end

    # Single use: the token is deleted on the first attempt, whether or not it
    # matches, so it can never be replayed into a second write.
    def consume(token, **operation)
      return false if token.blank? || !token.to_s.start_with?(PREFIX)

      stored = Rails.cache.read(cache_key(token))
      Rails.cache.delete(cache_key(token))
      return false if stored.blank?

      ActiveSupport::SecurityUtils.secure_compare(stored, fingerprint(**operation))
    end

    private

    def cache_key(token) = "mcp:confirm:#{token}"

    # Includes the user so a token issued to one account holder cannot be
    # redeemed by another, and the arguments so it cannot be repurposed.
    def fingerprint(user_id:, tool:, account_id:, args:)
      OpenSSL::HMAC.hexdigest(
        "SHA256",
        Rails.application.secret_key_base,
        [ user_id, tool, account_id, canonical(args) ].join("|"),
      )
    end

    # Argument order and symbol/string keys must not change the fingerprint.
    def canonical(value)
      case value
      when Hash  then value.to_h { |k, v| [ k.to_s, canonical(v) ] }.sort.to_json
      when Array then value.map { |v| canonical(v) }.to_json
      else value.to_s
      end
    end
  end
end
