require "rails_helper"
require "flodesk/test_helpers"

RSpec.describe "Write confirmation gate" do
  include Flodesk::TestHelpers

  let(:user) { User.create!(google_uid: "u1", email: "ada@example.com") }
  let(:other) { User.create!(google_uid: "u2", email: "bob@example.com") }
  let(:context) { { user_id: user.id, scopes: %w[flodesk:read flodesk:write] } }

  before do
    user.flodesk_accounts.create!(nickname: "Main", api_key: "fd_live_abcd1234")
    Rails.cache.clear
  end

  def response_text(res) = Array(res.content).filter_map { |c| c[:text] || c["text"] }.join("\n")

  def upsert(**args) = Tools::UpsertSubscriber.call(server_context: context, **args)

  def token_from(res) = response_text(res)[/cf_[A-Za-z0-9_-]+/]

  describe "the first call" do
    subject(:res) { upsert(email: "new@example.com") }

    it "does not perform the write" do
      res
      expect(WebMock).not_to have_requested(:post, %r{/subscribers})
    end

    it "explains exactly what would happen, naming the account" do
      expect(response_text(res)).to include("new@example.com", "Main", "1234")
    end

    it "returns a confirmation token" do
      expect(token_from(res)).to be_present
    end

    it "never includes the API key in the preview" do
      expect(response_text(res)).not_to include("fd_live_abcd1234")
    end
  end

  describe "the second call" do
    it "performs the write when the token matches" do
      token = token_from(upsert(email: "new@example.com"))
      stub_flodesk_upsert(email: "new@example.com")

      res = upsert(email: "new@example.com", confirm: token)

      expect(res).not_to be_error
      expect(WebMock).to have_requested(:post, %r{/subscribers}).once
    end

    # Replaying one token into two writes is the failure this prevents.
    it "refuses to reuse a token" do
      token = token_from(upsert(email: "new@example.com"))
      stub_flodesk_upsert(email: "new@example.com")
      upsert(email: "new@example.com", confirm: token)

      second = upsert(email: "new@example.com", confirm: token)

      expect(second).to be_error
      expect(WebMock).to have_requested(:post, %r{/subscribers}).once
    end

    # The token binds the arguments, so a model that gets approval for one
    # write cannot spend it on a different one.
    it "refuses a token issued for different arguments" do
      token = token_from(upsert(email: "new@example.com"))

      res = upsert(email: "someone-else@example.com", confirm: token)

      expect(res).to be_error
      expect(WebMock).not_to have_requested(:post, %r{/subscribers})
    end

    it "refuses a token issued to another user" do
      token = token_from(upsert(email: "new@example.com"))
      other.flodesk_accounts.create!(nickname: "Theirs", api_key: "fd_live_9999")

      res = Tools::UpsertSubscriber.call(
        server_context: { user_id: other.id, scopes: %w[flodesk:read flodesk:write] },
        email: "new@example.com", confirm: token,
      )

      expect(res).to be_error
    end

    it "refuses a made-up token" do
      expect(upsert(email: "new@example.com", confirm: "cf_totally-made-up")).to be_error
    end

    it "refuses a token that has expired" do
      token = token_from(upsert(email: "new@example.com"))

      travel(6.minutes) do
        expect(upsert(email: "new@example.com", confirm: token)).to be_error
      end
    end
  end

  describe "annotations" do
    it "marks unsubscribe destructive" do
      expect(Tools::UnsubscribeSubscriber.annotations_value.destructive_hint).to be(true)
    end

    it "marks upsert non-destructive but not read-only" do
      annotations = Tools::UpsertSubscriber.annotations_value
      expect(annotations.destructive_hint).to be(false)
      expect(annotations.read_only_hint).to be(false)
    end

    it "requires the write scope for every write tool" do
      writes = [ Tools::UpsertSubscriber, Tools::UnsubscribeSubscriber, Tools::BatchUpsertSubscribers ]
      writes.each { |t| expect(t.required_scope).to eq("flodesk:write") }
    end
  end

  describe Tools::BatchUpsertSubscribers do
    # A 200 that silently drops rows is exactly what an LLM will not notice,
    # so partial failures are reported explicitly rather than raised.
    it "reports partial failures rather than raising" do
      rows = [ { "email" => "a@example.com" }, { "email" => "bad" } ]
      res = described_class.call(server_context: context, subscribers: rows)
      token = token_from(res)

      stub_flodesk_batch(
        successes: [ flodesk_subscriber("email" => "a@example.com") ],
        failures: [ flodesk_batch_failure(index: 1, code: "invalid_email") ],
      )

      final = described_class.call(server_context: context, subscribers: rows, confirm: token)

      expect(response_text(final)).to include("1 succeeded", "1 failed")
    end
  end
end
