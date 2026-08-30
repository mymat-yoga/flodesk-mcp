module Tools
  class ListSubscribers < ApplicationTool
    tool_name "list_subscribers"
    description "List subscribers in a Flodesk account, optionally filtered by segment."
    input_schema(
      properties: account_argument.merge(
        segment_id: { type: "string", description: "Only subscribers in this segment." },
        per_page: { type: "integer", description: "How many to return (default 25, max 100)." },
      ),
      required: [],
    )
    read_only!

    def self.call(server_context:, account: nil, segment_id: nil, per_page: 25, **)
      with_account(server_context, account) do |client, resolved|
        page = client.subscribers.list(per_page: per_page.to_i.clamp(1, 100), segment_id: segment_id)
        return text("#{label(resolved)} has no matching subscribers.") if page.items.empty?

        text(page.items.map { |s| "#{s.email} (#{s.status})" }.join("\n"))
      end
    end
  end
end
