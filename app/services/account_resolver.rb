# Decides which connected Flodesk account a tool call acts on.
#
# The failure this exists to prevent is writing subscribers into the wrong
# client's list, so it guesses as little as possible: an unmatched or ambiguous
# name raises rather than quietly falling back to the default.
#
# Revoked accounts are kept in view purely so the errors can distinguish
# "you have no such account" from "that account needs reconnecting". The second
# is actionable; the first sends the caller looking in the wrong place.
class AccountResolver
  Error = Class.new(StandardError)
  NoAccounts = Class.new(Error)
  NoDefault = Class.new(Error)
  UnknownAccount = Class.new(Error)
  AmbiguousMatch = Class.new(Error)
  RevokedAccount = Class.new(Error)

  Resolution = Data.define(:account, :fuzzy)

  def initialize(user_id)
    @all = FlodeskAccount.where(user_id: user_id).order(:nickname).to_a
    @active = @all.reject(&:revoked?)
  end

  def resolve(name)
    raise NoAccounts, "No Flodesk accounts are connected. Connect one first." if all.empty?
    return Resolution.new(account: default_account, fuzzy: false) if name.blank?

    # Case-insensitive exact match is still exact: "main list" should not
    # trigger a confirmation prompt just for casing.
    if (exact = active.find { |a| a.nickname.casecmp?(name) })
      return Resolution.new(account: exact, fuzzy: false)
    end

    near = active.select { |a| a.nickname.downcase.include?(name.downcase) }
    return fuzzy_resolution(name, near) if near.any?

    raise_revoked_or_unknown(name)
  end

  private

  attr_reader :all, :active

  def fuzzy_resolution(name, near)
    if near.size > 1
      raise AmbiguousMatch,
        "#{name.inspect} matches more than one account: #{names(near)}. Use the exact nickname."
    end

    # Caller must confirm before acting on a fuzzy match.
    Resolution.new(account: near.first, fuzzy: true)
  end

  def raise_revoked_or_unknown(name)
    revoked = all.select(&:revoked?).find { |a| a.nickname.casecmp?(name) || a.nickname.downcase.include?(name.downcase) }

    if revoked
      raise RevokedAccount,
        "'#{revoked.nickname}' was rejected by Flodesk and needs reconnecting before it can be used."
    end

    raise UnknownAccount, "No connected account matches #{name.inspect}. Available: #{names(active)}."
  end

  def default_account
    return active.find(&:is_default?) if active.any?(&:is_default?)

    if (revoked = all.find { |a| a.is_default? && a.revoked? })
      raise NoDefault,
        "The default account '#{revoked.nickname}' needs reconnecting. Available: #{names(active)}."
    end

    raise NoDefault, "No default account is set. Available: #{names(active)}."
  end

  def names(list) = list.map(&:nickname).presence&.join(", ") || "none"
end
