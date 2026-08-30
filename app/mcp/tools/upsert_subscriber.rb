module Tools
  class UpsertSubscriber < ApplicationTool
    tool_name "upsert_subscriber"
    description "Create or update a subscriber in a Flodesk account. Requires confirmation."
    input_schema(
      properties: account_argument.merge(confirm_argument).merge(
        email: { type: "string", description: "The subscriber's email address." },
        first_name: { type: "string" },
        last_name: { type: "string" },
        segment_ids: { type: "array", items: { type: "string" }, description: "Segments to add them to." },
      ),
      required: [ "email" ],
    )
    write!

    def self.required_scope = McpAuthorization::WRITE_SCOPE

    def self.call(server_context:, email:, **args)
      attrs = args.slice(:first_name, :last_name, :segment_ids).compact
      gate_args = args.merge(email: email)

      with_confirmed_account(server_context, gate_args, "Will create or update #{email}") do |client, account|
        subscriber = client.subscribers.upsert(email: email, **attrs)
        text("Upserted #{subscriber.email} in #{label(account)}.")
      end
    end
  end
end
