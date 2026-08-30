module Tools
  # Placeholder for the write surface. The confirmation gate lands with the
  # rest of the write tools; this exists so scope enforcement is exercised.
  class UpsertSubscriber < ApplicationTool
    tool_name "upsert_subscriber"
    description "Create or update a subscriber in a Flodesk account."
    input_schema(
      properties: account_argument.merge(
        email: { type: "string", description: "The subscriber's email address." },
        first_name: { type: "string" },
        last_name: { type: "string" },
      ),
      required: [ "email" ],
    )
    annotations(read_only_hint: false, destructive_hint: false, idempotent_hint: true, open_world_hint: true)

    def self.required_scope = McpAuthorization::WRITE_SCOPE

    def self.call(server_context:, email:, account: nil, **attrs)
      with_account(server_context, account) do |client, resolved|
        subscriber = client.subscribers.upsert(email: email, **attrs.slice(:first_name, :last_name))
        text("Upserted #{subscriber.email} into #{label(resolved)}.")
      end
    end
  end
end
