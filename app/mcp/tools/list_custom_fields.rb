module Tools
  class ListCustomFields < ApplicationTool
    tool_name "list_custom_fields"
    description "List the custom fields defined in a Flodesk account."
    input_schema(properties: account_argument, required: [])
    read_only!

    def self.call(server_context:, account: nil, **)
      with_account(server_context, account) do |client, resolved|
        fields = client.custom_fields.list.items
        return text("#{label(resolved)} has no custom fields.") if fields.empty?

        text(fields.map { |f| "#{f.key}: #{f.label}" }.join("\n"))
      end
    end
  end
end
