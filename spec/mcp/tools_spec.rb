require "rails_helper"
require "flodesk/test_helpers"

# Tools never touch HTTP or OAuth, so they are tested directly. This is the
# payoff of passing an identity in server_context rather than a request.
RSpec.describe "MCP tools" do
  include Flodesk::TestHelpers

  let(:user) { User.create!(google_uid: "u1", email: "ada@example.com") }
  let(:context) { { user_id: user.id, scopes: [ "flodesk:read" ] } }

  def add(nickname, revoked_at: nil)
    user.flodesk_accounts.create!(
      nickname: nickname, api_key: "fd_live_key#{nickname.parameterize}1234", revoked_at: revoked_at,
    )
  end

  def response_text(res) = Array(res.content).filter_map { |c| c[:text] || c["text"] }.join("\n")

  describe Tools::ListAccounts do
    it "lists nicknames with masked keys and flags" do
      add("Main")
      add("Archive", revoked_at: Time.current)

      text = response_text(described_class.call(server_context: context))

      expect(text).to include("Main", "default", "Archive", "needs reconnecting")
      expect(text).not_to include("fd_live")
    end

    it "reports when nothing is connected" do
      expect(response_text(described_class.call(server_context: context))).to include("No Flodesk accounts")
    end
  end

  describe Tools::ListSegments do
    before { add("Main") }

    it "returns the segments" do
      stub_flodesk(:get, "/segments?per_page=100",
        response: flodesk_list([ flodesk_segment("id" => "seg_1", "name" => "VIPs") ]))

      expect(response_text(described_class.call(server_context: context))).to include("seg_1", "VIPs")
    end

    it "says so when there are none" do
      stub_flodesk(:get, "/segments?per_page=100", response: flodesk_list([]))

      expect(response_text(described_class.call(server_context: context))).to include("no segments")
    end

    it "resolves an account by nickname" do
      add("Client B")
      stub_flodesk(:get, "/segments?per_page=100", response: flodesk_list([]))

      res = described_class.call(server_context: context, account: "Client B")

      expect(res).not_to be_error
    end

    # A fuzzy match must be confirmed before it is acted on, so a near-miss
    # never silently reads from the wrong client's account.
    it "asks for confirmation on a fuzzy account match" do
      res = described_class.call(server_context: context, account: "mai")

      expect(res).to be_error
      expect(response_text(res)).to include("Did you mean")
    end

    it "lists valid nicknames when the account is unknown" do
      res = described_class.call(server_context: context, account: "nope")

      expect(res).to be_error
      expect(response_text(res)).to include("Main")
    end

    # A key revoked at Flodesk mid-session must degrade to a clear reconnect
    # message and stop being retried, not raise.
    it "revokes the account and explains when Flodesk rejects the key" do
      stub_flodesk_error(:get, "/segments?per_page=100", status: 401, code: "unauthorized")

      res = described_class.call(server_context: context)

      expect(res).to be_error
      expect(response_text(res)).to include("Reconnect")
      expect(user.flodesk_accounts.sole.reload).to be_revoked
    end

    it "explains a rate limit without revoking" do
      stub_flodesk_rate_limited(:get, "/segments?per_page=100")

      res = described_class.call(server_context: context)

      expect(response_text(res)).to include("rate limiting")
      expect(user.flodesk_accounts.sole.reload).not_to be_revoked
    end

    it "never leaks the API key in an error" do
      stub_flodesk_error(:get, "/segments?per_page=100", status: 500, code: "boom")

      expect(response_text(described_class.call(server_context: context))).not_to include("fd_live")
    end
  end

  describe Tools::ListWorkflows do
    it "returns id and name" do
      add("Main")
      stub_flodesk(:get, "/workflows", response: flodesk_list([ { "id" => "wf_1", "name" => "Welcome" } ]))

      expect(response_text(described_class.call(server_context: context))).to include("wf_1", "Welcome")
    end
  end

  describe Tools::ListCustomFields do
    it "returns key and label" do
      add("Main")
      stub_flodesk(:get, "/custom-fields", response: flodesk_list([ { "key" => "tier", "label" => "Tier" } ]))

      expect(response_text(described_class.call(server_context: context))).to include("tier", "Tier")
    end
  end

  describe Tools::GetSubscriber do
    it "returns the subscriber with their segments" do
      add("Main")
      stub_flodesk_retrieve("ada@example.com",
        "email" => "ada@example.com", "status" => "active",
        "segments" => [ { "id" => "seg_1", "name" => "VIPs" } ])

      text = response_text(described_class.call(server_context: context, id_or_email: "ada@example.com"))

      expect(text).to include("ada@example.com", "VIPs")
    end
  end

  describe "annotations" do
    # The SDK defaults destructive_hint to true, so a read tool that forgets to
    # declare itself is advertised to clients as unsafe.
    it "marks every read tool read-only" do
      read_tools = Tools.all.select { |t| t.required_scope == "flodesk:read" }

      expect(read_tools).to be_present
      read_tools.each do |tool|
        expect(tool.annotations_value&.read_only_hint).to be(true), "#{tool.tool_name} is not marked read-only"
        expect(tool.annotations_value&.destructive_hint).to be(false), "#{tool.tool_name} is marked destructive"
      end
    end
  end
end
