module Tools
  class ListAccounts < ApplicationTool
    tool_name "list_accounts"
    description "List the Flodesk accounts connected by this user, and which is the default."
    input_schema(properties: {}, required: [])
    read_only!

    def self.call(server_context:, **)
      accounts = FlodeskAccount.where(user_id: server_context[:user_id]).order(:nickname)
      return text("No Flodesk accounts are connected.") if accounts.empty?

      # Deliberately reports revoked accounts rather than hiding them, so the
      # model can tell the user what to fix instead of retrying blindly.
      text(accounts.map { |a|
        flags = [ ("default" if a.is_default?), ("needs reconnecting" if a.revoked?) ].compact
        "#{a.nickname} (••••#{a.api_key_last4})#{" - #{flags.join(', ')}" if flags.any?}"
      }.join("\n"))
    end
  end
end
