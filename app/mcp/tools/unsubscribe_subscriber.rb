module Tools
  # The most dangerous tool in the set: unsubscribing is not reversible through
  # the API, so it is marked destructive as well as gated by confirmation.
  class UnsubscribeSubscriber < ApplicationTool
    tool_name "unsubscribe_subscriber"
    description "Unsubscribe someone from a Flodesk account. Not reversible. Requires confirmation."
    input_schema(
      properties: account_argument.merge(confirm_argument).merge(
        id_or_email: { type: "string", description: "The subscriber's email address or Flodesk id." },
      ),
      required: [ "id_or_email" ],
    )
    write!(destructive: true)

    def self.required_scope = McpAuthorization::WRITE_SCOPE

    def self.call(server_context:, id_or_email:, **args)
      gate_args = args.merge(id_or_email: id_or_email)
      preview = "Will UNSUBSCRIBE #{id_or_email}, which cannot be undone,"

      with_confirmed_account(server_context, gate_args, preview) do |client, account|
        client.subscribers.unsubscribe(id_or_email)
        text("Unsubscribed #{id_or_email} from #{label(account)}.")
      end
    end
  end
end
