# Sessions are rows, not just cookies, so a user can revoke access from a lost
# device. This app is a vault for third-party API keys; a signed cookie alone
# would stay valid until it expired.
class Session < ApplicationRecord
  belongs_to :user
end
