module Tools
  class CreateSegment < ApplicationTool
    tool_name "create_segment"
    description "Create a new segment in a Flodesk account. Requires confirmation."
    input_schema(
      properties: account_argument.merge(confirm_argument).merge(
        name: { type: "string" },
        color: { type: "string", description: "Hex colour, e.g. #ffeecc." },
      ),
      required: [ "name" ],
    )
    write!

    def self.required_scope = McpAuthorization::WRITE_SCOPE

    def self.call(server_context:, name:, **args)
      gate_args = args.merge(name: name)
      attrs = args.slice(:color).compact

      with_confirmed_account(server_context, gate_args, "Will create the segment #{name.inspect}") do |client, account|
        segment = client.segments.create(name: name, **attrs)
        text("Created segment #{segment.name} (#{segment.id}) in #{label(account)}.")
      end
    end
  end
end
