module Tools
  class BatchUpsertSubscribers < ApplicationTool
    tool_name "batch_upsert_subscribers"
    description "Create or update many subscribers at once. Requires confirmation."
    input_schema(
      properties: account_argument.merge(confirm_argument).merge(
        subscribers: {
          type: "array",
          description: "Rows to upsert, each with at least an email.",
          items: { type: "object" }
        },
      ),
      required: [ "subscribers" ],
    )
    write!

    def self.required_scope = McpAuthorization::WRITE_SCOPE

    def self.call(server_context:, subscribers:, **args)
      rows = Array(subscribers)
      return error("No subscribers given.") if rows.empty?

      gate_args = args.merge(subscribers: rows)
      preview = "Will create or update #{rows.size} #{'subscriber'.pluralize(rows.size)}"

      with_confirmed_account(server_context, gate_args, preview) do |client, account|
        # raise_on_failure: false because a 200 that silently drops rows is
        # exactly what a model will not notice. Report both sides explicitly.
        result = client.subscribers.batch_upsert(rows, raise_on_failure: false)
        summarise(result, account)
      end
    end

    def self.summarise(result, account)
      successes = Array(result.successes).size
      failures = Array(result.failures)
      lines = [ "#{successes} succeeded, #{failures.size} failed in #{label(account)}." ]
      failures.each { |f| lines << "  row #{f.index}: #{f.code} #{f.message}" }
      failures.any? ? error(lines.join("\n")) : text(lines.first)
    end
  end
end
