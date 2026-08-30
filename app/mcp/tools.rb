# Registry of every tool the MCP server exposes.
module Tools
  READ = [
    Tools::ListAccounts,
    Tools::ListSegments,
    Tools::ListSubscribers,
    Tools::GetSubscriber,
    Tools::ListCustomFields,
    Tools::ListWorkflows
  ].freeze

  WRITE = [
    Tools::UpsertSubscriber,
    Tools::BatchUpsertSubscribers,
    Tools::AddSubscriberToSegments,
    Tools::RemoveSubscriberFromSegments,
    Tools::AddSubscriberToWorkflow,
    Tools::CreateSegment,
    Tools::UnsubscribeSubscriber
  ].freeze

  def self.all = READ + WRITE

  def self.find(name) = all.find { |t| t.tool_name == name.to_s }
end
