require "rails_helper"
require "flodesk/test_helpers"

RSpec.describe "MCP end to end" do
  include Flodesk::TestHelpers

  let(:user) { User.create!(google_uid: "u1", email: "ada@example.com") }
  let!(:account) { user.flodesk_accounts.create!(nickname: "Main", api_key: "fd_live_abcd1234") }
  let(:write_token) { access_token_for(user, scopes: "flodesk:read flodesk:write") }

  before { Rails.cache.clear }

  describe "tools/list" do
    it "advertises every tool" do
      mcp_call("tools/list", token: write_token)

      names = mcp_result["tools"].map { |t| t["name"] }
      expect(names).to include("list_accounts", "list_segments", "upsert_subscriber", "unsubscribe_subscriber")
      expect(names.size).to eq(Tools.all.size)
    end

    it "advertises unsubscribe as destructive and reads as read-only" do
      mcp_call("tools/list", token: write_token)

      by_name = mcp_result["tools"].index_by { |t| t["name"] }
      expect(by_name["unsubscribe_subscriber"]["annotations"]["destructiveHint"]).to be(true)
      expect(by_name["list_segments"]["annotations"]["readOnlyHint"]).to be(true)
    end
  end

  # The whole point of the gate: a write cannot happen on the first call, even
  # from a fully scoped token, and the confirmation round-trip works over HTTP.
  describe "the confirmation round trip" do
    it "previews first, then writes only after confirmation" do
      mcp_call("tools/call", { name: "upsert_subscriber", arguments: { email: "new@example.com" } },
        token: write_token)

      preview = mcp_tool_text
      expect(preview).to include("Nothing has been changed yet", "Main", "1234")
      expect(WebMock).not_to have_requested(:post, %r{/subscribers})

      token = preview[/cf_[A-Za-z0-9_-]+/]
      stub_flodesk_upsert(email: "new@example.com")

      mcp_call(
        "tools/call",
        { name: "upsert_subscriber", arguments: { email: "new@example.com", confirm: token } },
        token: write_token, id: 2,
      )

      expect(response).to have_http_status(:ok)
      expect(mcp_tool_text).to include("Upserted")
      expect(WebMock).to have_requested(:post, %r{/subscribers}).once
    end
  end

  # Walk the path twice: the same identity used repeatedly must stay isolated
  # and stateless, since the transport holds nothing between requests.
  describe "repeated calls" do
    it "serves the same tool twice without leaking state" do
      2.times do |i|
        stub_flodesk(:get, "/segments?per_page=100", response: flodesk_list([ flodesk_segment("name" => "VIPs") ]))
        mcp_call("tools/call", { name: "list_segments", arguments: {} }, token: write_token, id: i)

        expect(response).to have_http_status(:ok)
        expect(mcp_tool_text).to include("VIPs")
      end
    end

    it "does not let one user's token reach another user's accounts" do
      other = User.create!(google_uid: "u2", email: "bob@example.com")
      other.flodesk_accounts.create!(nickname: "Theirs", api_key: "fd_live_9999")

      mcp_call("tools/call", { name: "list_accounts", arguments: {} }, token: access_token_for(other))

      expect(mcp_tool_text).to include("Theirs")
      expect(mcp_tool_text).not_to include("Main")
    end
  end
end
