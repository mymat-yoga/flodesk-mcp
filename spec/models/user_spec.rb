require "rails_helper"

RSpec.describe User do
  describe ".from_google_auth" do
    it "creates a user from the auth hash" do
      user = described_class.from_google_auth(google_auth_hash)

      expect(user).to be_persisted
      expect(user.google_uid).to eq("108120121212121212121")
      expect(user.email).to eq("ada@example.com")
      expect(user.name).to eq("Ada Lovelace")
      expect(user.avatar_url).to eq("https://lh3.google.com/ada.jpg")
    end

    it "returns the existing user on repeat sign-in rather than duplicating" do
      first  = described_class.from_google_auth(google_auth_hash)
      second = described_class.from_google_auth(google_auth_hash)

      expect(second.id).to eq(first.id)
      expect(described_class.count).to eq(1)
    end

    it "refreshes profile details that changed at Google" do
      user = described_class.from_google_auth(google_auth_hash)

      described_class.from_google_auth(
        google_auth_hash(name: "Ada King", image: "https://lh3.google.com/new.jpg"),
      )

      expect(user.reload.name).to eq("Ada King")
      expect(user.avatar_url).to eq("https://lh3.google.com/new.jpg")
    end

    # google_uid is the stable identity; email is mutable at Google. Matching on
    # email would orphan the user from their connected Flodesk accounts.
    it "keeps the same user when their Google email changes" do
      user = described_class.from_google_auth(google_auth_hash)

      returning = described_class.from_google_auth(google_auth_hash(email: "ada@newdomain.com"))

      expect(returning.id).to eq(user.id)
      expect(described_class.count).to eq(1)
      expect(user.reload.email).to eq("ada@newdomain.com")
    end
    # Two simultaneous first sign-ins both find no row and both insert. The
    # unique index on google_uid makes the loser raise, so the retry is what
    # keeps a concurrent double-click from 500ing.
    it "survives a concurrent first sign-in for the same Google account" do
      auth = google_auth_hash

      # Simulate losing the race: on the first lookup only, the row appears
      # after we look up but before we save. Later lookups behave normally.
      calls = 0
      allow(described_class).to receive(:find_or_initialize_by).and_wrap_original do |orig, attrs|
        calls += 1
        if calls == 1
          described_class.create!(google_uid: attrs[:google_uid], email: "racer@example.com")
          described_class.new(google_uid: attrs[:google_uid])
        else
          orig.call(attrs)
        end
      end

      user = described_class.from_google_auth(auth)

      expect(described_class.count).to eq(1)
      expect(user).to be_persisted
      expect(user.email).to eq("ada@example.com")
    end
  end
end
