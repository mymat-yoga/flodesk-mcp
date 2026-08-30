module Tools
  class GetSubscriber < ApplicationTool
    tool_name "get_subscriber"
    description "Retrieve one subscriber from a Flodesk account by email or id."
    input_schema(
      properties: account_argument.merge(
        id_or_email: { type: "string", description: "The subscriber's email address or Flodesk id." },
      ),
      required: [ "id_or_email" ],
    )
    read_only!

    def self.call(server_context:, id_or_email:, account: nil, **)
      with_account(server_context, account) do |client, _resolved|
        s = client.subscribers.retrieve(id_or_email)
        text("#{s.email} (#{s.status})\nsegments: #{Array(s.segments).map(&:name).join(', ').presence || 'none'}")
      end
    end
  end
end
