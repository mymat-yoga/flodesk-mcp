# RFC 8707 Resource Indicators. Doorkeeper 5.9 has no native support, so the
# `resource` parameter is carried from /oauth/authorize onto the grant, then
# onto the access token, via custom_access_token_attributes.
#
# The column is named `resource` to match the RFC's parameter name, because
# Doorkeeper slices custom attributes out of the request params by name.
#
# Without this a token minted for another MCP server would be accepted here,
# which is the confused-deputy attack the MCP spec requires servers to prevent.
class AddResourceToDoorkeeper < ActiveRecord::Migration[8.1]
  def change
    add_column :oauth_access_grants, :resource, :string
    add_column :oauth_access_tokens, :resource, :string
  end
end
