# Registry of every tool the MCP server exposes.
module Tools
  def self.all
    @all ||= [
      Tools::ListAccounts,
      Tools::ListSegments,
      Tools::ListSubscribers,
      Tools::GetSubscriber,
      Tools::ListCustomFields,
      Tools::ListWorkflows,
      Tools::UpsertSubscriber
    ].freeze
  end

  def self.find(name) = all.find { |t| t.tool_name == name.to_s }
end
