module Tools
  class AddSubscriberToWorkflow < ApplicationTool
    tool_name "add_subscriber_to_workflow"
    description "Add a subscriber to a workflow, which may start sending them email. Requires confirmation."
    input_schema(
      properties: account_argument.merge(confirm_argument).merge(
        workflow_id: { type: "string" },
        email: { type: "string" },
      ),
      required: %w[workflow_id email],
    )
    write!

    def self.required_scope = McpAuthorization::WRITE_SCOPE

    def self.call(server_context:, workflow_id:, email:, **args)
      gate_args = args.merge(workflow_id: workflow_id, email: email)
      preview = "Will add #{email} to workflow #{workflow_id}, which may start sending them email,"

      with_confirmed_account(server_context, gate_args, preview) do |client, account|
        client.workflows.add_subscriber(workflow_id, email: email)
        text("Added #{email} to workflow #{workflow_id} in #{label(account)}.")
      end
    end
  end
end
