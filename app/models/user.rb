class User < ApplicationRecord
  has_many :sessions, dependent: :destroy
  has_many :flodesk_accounts, dependent: :destroy

  # google_uid is the stable identity. Google emails are mutable, so matching on
  # email would orphan a returning user from their connected Flodesk accounts.
  def self.from_google_auth(auth)
    attempts = 0
    begin
      user = find_or_initialize_by(google_uid: auth.uid)
      user.update!(
        email: auth.info.email,
        name: auth.info.name,
        avatar_url: auth.info.image,
      )
      user
    rescue ActiveRecord::RecordNotUnique
      # Concurrent first sign-in: another request inserted the row between our
      # lookup and our save. Retrying finds it and updates instead.
      attempts += 1
      raise if attempts > 1

      retry
    end
  end
end
