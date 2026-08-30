module Tools
  class ListWorkflows < ApplicationTool
    tool_name "list_workflows"
    description "List the workflows in a Flodesk account."
    input_schema(properties: account_argument, required: [])
    read_only!

    def self.call(server_context:, account: nil, **)
      with_account(server_context, account) do |client, resolved|
        workflows = client.workflows.list.items
        return text("#{label(resolved)} has no workflows.") if workflows.empty?

        text(workflows.map { |w| "#{w.id}: #{w.name} (#{w.status})" }.join("\n"))
      end
    end
  end
end
