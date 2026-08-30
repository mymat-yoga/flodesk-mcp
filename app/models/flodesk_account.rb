class FlodeskAccount < ApplicationRecord
  belongs_to :user

  # Non-deterministic: the key is never queried by value, and non-deterministic
  # mode resists the equality-inference leak deterministic encryption permits.
  encrypts :api_key

  scope :active, -> { where(revoked_at: nil) }

  validates :nickname, presence: true, uniqueness: { scope: :user_id }
  validates :api_key, presence: true

  before_validation :derive_api_key_last4
  before_validation :claim_default_when_first

  def revoked? = revoked_at.present?

  private

  # Stored separately so the UI, logs and error messages can identify a key
  # without the key itself ever leaving the encrypted column.
  def derive_api_key_last4
    self.api_key_last4 = api_key.to_s.last(4) if api_key.present?
  end

  def claim_default_when_first
    return if persisted? || is_default?

    self.is_default = !self.class.where(user_id: user_id).exists?
  end
end
