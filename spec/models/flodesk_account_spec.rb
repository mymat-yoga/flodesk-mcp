require "rails_helper"

RSpec.describe FlodeskAccount do
  let(:user) { User.create!(google_uid: "u1", email: "ada@example.com") }

  def build_account(**overrides)
    user.flodesk_accounts.new({ nickname: "Main List", api_key: "fd_live_abcd1234" }.merge(overrides))
  end

  describe "encryption" do
    it "does not store the API key as plaintext" do
      account = build_account
      account.save!

      raw = described_class.connection.select_value(
        "SELECT api_key FROM flodesk_accounts WHERE id = #{account.id}",
      )

      expect(raw).not_to include("fd_live_abcd1234")
      expect(account.reload.api_key).to eq("fd_live_abcd1234")
    end

    # Non-deterministic encryption means the same key stored twice produces
    # different ciphertext, so an attacker with DB read access cannot tell
    # which users share a key.
    it "produces different ciphertext for the same key" do
      other = User.create!(google_uid: "u2", email: "bob@example.com")
      a = build_account.tap(&:save!)
      b = other.flodesk_accounts.create!(nickname: "Main List", api_key: "fd_live_abcd1234")

      raws = described_class.connection.select_values(
        "SELECT api_key FROM flodesk_accounts WHERE id IN (#{a.id}, #{b.id})",
      )

      expect(raws.uniq.size).to eq(2)
    end
  end

  describe "api_key_last4" do
    it "is derived from the key so the UI never needs the key itself" do
      expect(build_account.tap(&:save!).api_key_last4).to eq("1234")
    end

    it "tracks the new value when the key is rotated" do
      account = build_account.tap(&:save!)
      account.update!(api_key: "fd_live_zzzz9876")

      expect(account.reload.api_key_last4).to eq("9876")
    end
  end

  describe "defaults" do
    it "makes the first account for a user the default automatically" do
      expect(build_account.tap(&:save!)).to be_is_default
    end

    it "does not steal default status from an existing account" do
      build_account(nickname: "First").save!
      second = build_account(nickname: "Second").tap(&:save!)

      expect(second).not_to be_is_default
    end

    it "refuses a second default at the database level" do
      build_account(nickname: "First").save!

      expect {
        described_class.connection.execute(
          "UPDATE flodesk_accounts SET is_default = true WHERE nickname = 'First'; " \
          "INSERT INTO flodesk_accounts (user_id, nickname, api_key, api_key_last4, is_default, created_at, updated_at) " \
          "VALUES (#{user.id}, 'Second', 'x', '0000', true, NOW(), NOW())",
        )
      }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  describe ".active" do
    it "excludes revoked accounts" do
      live = build_account(nickname: "Live").tap(&:save!)
      build_account(nickname: "Dead", revoked_at: Time.current).save!

      expect(described_class.active).to contain_exactly(live)
    end
  end
end
