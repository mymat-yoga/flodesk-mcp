require "rails_helper"

RSpec.describe AccountResolver do
  let(:user) { User.create!(google_uid: "u1", email: "ada@example.com") }

  def add(nickname, is_default: false, revoked_at: nil)
    user.flodesk_accounts.create!(
      nickname: nickname, api_key: "fd_live_#{nickname.parameterize}",
      is_default: is_default, revoked_at: revoked_at,
    )
  end

  def make_default(account)
    FlodeskAccount.transaction do
      user.flodesk_accounts.where(is_default: true).update_all(is_default: false)
      account.update!(is_default: true)
    end
    account
  end

  subject(:resolver) { described_class.new(user.id) }

  describe "when no name is given" do
    it "uses the default account" do
      add("First")
      main = make_default(add("Main"))

      expect(resolver.resolve(nil).account).to eq(main)
      expect(resolver.resolve(nil).fuzzy).to be(false)
    end

    it "treats a blank string the same as omitting it" do
      only = add("Only")
      expect(resolver.resolve("").account).to eq(only)
    end

    it "raises when the user has no accounts at all" do
      expect { resolver.resolve(nil) }.to raise_error(AccountResolver::NoAccounts)
    end

    # A revoked default must not silently fall through to another account:
    # that would write to the wrong list.
    it "raises rather than picking a different account when the default is revoked" do
      d = add("Main", is_default: true)
      add("Other")
      d.update!(revoked_at: Time.current)

      expect { resolver.resolve(nil) }.to raise_error(AccountResolver::NoDefault, /Main/)
    end
  end

  describe "when a name is given" do
    it "matches exactly, ignoring case" do
      main = add("Main List")
      expect(resolver.resolve("main list").account).to eq(main)
      expect(resolver.resolve("main list").fuzzy).to be(false)
    end

    it "prefers an exact match over a longer fuzzy candidate" do
      exact = add("Client A")
      add("Client A Archive")

      expect(resolver.resolve("Client A").account).to eq(exact)
      expect(resolver.resolve("Client A").fuzzy).to be(false)
    end

    it "flags a single substring match as fuzzy so the caller confirms" do
      main = add("Main List")
      resolution = resolver.resolve("main")

      expect(resolution.account).to eq(main)
      expect(resolution.fuzzy).to be(true)
    end

    it "refuses to guess between two substring matches" do
      add("Client A")
      add("Client A Archive")

      expect { resolver.resolve("client") }.to raise_error(AccountResolver::AmbiguousMatch)
    end

    it "lists the valid nicknames when nothing matches" do
      add("Main List")
      add("Newsletter")

      expect { resolver.resolve("Man List") }
        .to raise_error(AccountResolver::UnknownAccount, /Main List.*Newsletter/m)
    end

    it "says a revoked account needs reconnecting rather than calling it unknown" do
      add("Main List", revoked_at: Time.current)

      expect { resolver.resolve("Main List") }
        .to raise_error(AccountResolver::RevokedAccount, /Main List.*reconnect/mi)
    end

    it "never puts an API key in an error message" do
      add("Main List")

      expect { resolver.resolve("nope") }.to raise_error(/^(?!.*fd_live).*$/m)
    end
  end
end
