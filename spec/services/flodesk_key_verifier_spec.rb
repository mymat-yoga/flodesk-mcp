require "rails_helper"
require "flodesk/test_helpers"

RSpec.describe FlodeskKeyVerifier do
  include Flodesk::TestHelpers

  let(:user) { User.create!(google_uid: "u1", email: "ada@example.com") }
  let(:account) do
    user.flodesk_accounts.create!(nickname: "Main List", api_key: "fd_live_abcd1234")
  end

  let(:probe_path) { "/segments?per_page=1" }

  def stub_probe_ok
    stub_flodesk(:get, probe_path, response: flodesk_list([ flodesk_segment ]))
  end

  describe "#call" do
    it "records verified_at when Flodesk accepts the key" do
      stub_probe_ok

      result = described_class.new(account).call

      expect(result.ok).to be(true)
      expect(account.reload.verified_at).to be_present
      expect(account.revoked_at).to be_nil
    end

    it "clears a previous revocation when the key works again" do
      account.update!(revoked_at: 1.day.ago)
      stub_probe_ok

      described_class.new(account).call

      expect(account.reload).not_to be_revoked
    end

    it "revokes immediately when Flodesk rejects the credentials" do
      stub_flodesk_error(:get, probe_path, status: 401, code: "unauthorized")

      result = described_class.new(account).call

      expect(result.ok).to be(false)
      expect(account.reload).to be_revoked
      expect(described_class.new(account)).to be_a(described_class)
    end

    # Rate limits and outages say nothing about whether the key is valid.
    # Revoking on them would punish the user for Flodesk's downtime.
    it "does not revoke when Flodesk is rate limiting" do
      stub_flodesk_rate_limited(:get, probe_path)

      result = described_class.new(account).call

      expect(result.ok).to be(false)
      expect(account.reload).not_to be_revoked
    end

    it "does not revoke when Flodesk returns a server error" do
      stub_flodesk_error(:get, probe_path, status: 503, code: "unavailable")

      result = described_class.new(account).call

      expect(result.ok).to be(false)
      expect(account.reload).not_to be_revoked
    end

    # A health check that retries makes the user's browser hang for the same
    # answer. The client defaults to 2 retries, so this must be overridden.
    it "does not retry a rate-limited probe" do
      stub_flodesk_rate_limited(:get, probe_path)

      described_class.new(account).call

      expect(WebMock).to have_requested(:get, "https://api.flodesk.com/v1#{probe_path}").once
    end

    it "never puts the API key in the returned message" do
      stub_flodesk_error(:get, probe_path, status: 401, code: "unauthorized")

      result = described_class.new(account).call

      expect(result.message).not_to include("fd_live_abcd1234")
      expect(result.message).to include("1234")
    end
  end
end
