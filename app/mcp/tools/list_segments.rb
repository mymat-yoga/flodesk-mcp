module Tools
  class ListSegments < ApplicationTool
    tool_name "list_segments"
    description "List the segments in a Flodesk account."
    input_schema(properties: account_argument, required: [])
    read_only!

    def self.call(server_context:, account: nil, **)
      with_account(server_context, account) do |client, resolved|
        segments = client.segments.list(per_page: 100).items
        return text("#{label(resolved)} has no segments.") if segments.empty?

        text(segments.map { |s| "#{s.id}: #{s.name}" }.join("\n"))
      end
    end
  end
end
