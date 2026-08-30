module Tools
  class RemoveSubscriberFromSegments < ApplicationTool
    tool_name "remove_subscriber_from_segments"
    description "Remove a subscriber from one or more segments. Requires confirmation."
    input_schema(
      properties: account_argument.merge(confirm_argument).merge(
        id_or_email: { type: "string" },
        segment_ids: { type: "array", items: { type: "string" } },
      ),
      required: %w[id_or_email segment_ids],
    )
    write!(destructive: true)

    def self.required_scope = McpAuthorization::WRITE_SCOPE

    def self.call(server_context:, id_or_email:, segment_ids:, **args)
      ids = Array(segment_ids)
      gate_args = args.merge(id_or_email: id_or_email, segment_ids: ids)

      with_confirmed_account(server_context, gate_args, "Will remove #{id_or_email} from #{ids.size} segment(s)") do |client, account|
        client.subscribers.remove_from_segments(id_or_email, ids)
        text("Removed #{id_or_email} from #{ids.join(', ')} in #{label(account)}.")
      end
    end
  end
end
