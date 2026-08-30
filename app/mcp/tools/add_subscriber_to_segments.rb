module Tools
  class AddSubscriberToSegments < ApplicationTool
    tool_name "add_subscriber_to_segments"
    description "Add a subscriber to one or more segments. Requires confirmation."
    input_schema(
      properties: account_argument.merge(confirm_argument).merge(
        id_or_email: { type: "string" },
        segment_ids: { type: "array", items: { type: "string" } },
      ),
      required: %w[id_or_email segment_ids],
    )
    write!

    def self.required_scope = McpAuthorization::WRITE_SCOPE

    def self.call(server_context:, id_or_email:, segment_ids:, **args)
      ids = Array(segment_ids)
      gate_args = args.merge(id_or_email: id_or_email, segment_ids: ids)

      with_confirmed_account(server_context, gate_args, "Will add #{id_or_email} to #{ids.size} segment(s)") do |client, account|
        client.subscribers.add_to_segments(id_or_email, ids)
        text("Added #{id_or_email} to #{ids.join(', ')} in #{label(account)}.")
      end
    end
  end
end
