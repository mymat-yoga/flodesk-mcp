class AccountsController < ApplicationController
  before_action :set_account, only: %i[destroy make_default]

  def index
    @accounts = accounts.order(is_default: :desc, nickname: :asc)
    @account = accounts.new
  end

  # The key is verified before it is kept. Storing an unusable key would
  # surface later as opaque tool failures, far from where the user could fix it.
  def create
    @account = accounts.new(account_params)
    result = nil

    FlodeskAccount.transaction do
      @account.save!
      result = FlodeskKeyVerifier.new(@account).call
      raise ActiveRecord::Rollback unless result.ok
    end

    if result&.ok
      redirect_to(accounts_path, notice: result.message)
    else
      render_index_with_error(result&.message)
    end
  rescue ActiveRecord::RecordInvalid => e
    render_index_with_error(e.record.errors.full_messages.to_sentence)
  end

  def make_default
    # Unset before set: the partial unique index rejects two defaults, so the
    # order matters and both statements must share a transaction.
    FlodeskAccount.transaction do
      accounts.where(is_default: true).update_all(is_default: false)
      @account.update!(is_default: true)
    end

    redirect_to(accounts_path, notice: "'#{@account.nickname}' is now the default.")
  end

  def destroy
    @account.destroy!
    redirect_to(accounts_path, notice: "Disconnected '#{@account.nickname}'.")
  end

  private

  # Scoping every lookup through the current user is the authorization boundary.
  # A missing record and someone else's record are indistinguishable by design.
  def accounts = current_user.flodesk_accounts

  def set_account
    @account = accounts.find(params[:id])
  rescue ActiveRecord::RecordNotFound
    head(:not_found)
  end

  def account_params
    params.expect(flodesk_account: %i[nickname api_key])
  end

  def render_index_with_error(message)
    @accounts = accounts.order(is_default: :desc, nickname: :asc)
    # Rebuild the form object without the rejected key, so it is never echoed.
    @account = accounts.new(nickname: @account&.nickname)
    flash.now[:alert] = message || "Could not connect that account."
    render(:index, status: :unprocessable_content)
  end
end
