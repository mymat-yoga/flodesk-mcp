require "rails_helper"
require "flodesk/test_helpers"

RSpec.describe "Accounts" do
  include Flodesk::TestHelpers

  let(:probe_path) { "/segments?per_page=1" }

  def stub_probe_ok
    stub_flodesk(:get, probe_path, response: flodesk_list([ flodesk_segment ]))
  end

  def connect(nickname: "Main List", api_key: "fd_live_abcd1234")
    post "/accounts", params: { flodesk_account: { nickname: nickname, api_key: api_key } }
  end

  describe "GET /accounts" do
    it "requires sign-in" do
      get "/accounts"
      expect(response).to redirect_to("/")
    end

    it "never renders the API key, only the last four" do
      sign_in_via_google
      stub_probe_ok
      connect

      get "/accounts"

      expect(response.body).not_to include("fd_live_abcd1234")
      expect(response.body).to include("1234")
    end
  end

  describe "POST /accounts" do
    before { sign_in_via_google }

    it "verifies the key before storing it" do
      stub_probe_ok

      expect { connect }.to change(FlodeskAccount, :count).by(1)

      account = FlodeskAccount.last
      expect(account.verified_at).to be_present
      expect(account.nickname).to eq("Main List")
    end

    # Storing a key that does not work would produce tool failures later,
    # far from the place the user could fix it.
    it "refuses to store a key Flodesk rejects" do
      stub_flodesk_error(:get, probe_path, status: 401, code: "unauthorized")

      expect { connect }.not_to change(FlodeskAccount, :count)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "does not echo the rejected key back to the page" do
      stub_flodesk_error(:get, probe_path, status: 401, code: "unauthorized")
      connect

      expect(response.body).not_to include("fd_live_abcd1234")
    end
  end

  describe "PATCH /accounts/:id/make_default" do
    before { sign_in_via_google }

    it "moves the default without tripping the single-default index" do
      stub_probe_ok
      connect(nickname: "First")
      connect(nickname: "Second", api_key: "fd_live_wxyz5678")

      second = FlodeskAccount.find_by!(nickname: "Second")
      patch "/accounts/#{second.id}/make_default"

      expect(second.reload).to be_is_default
      expect(FlodeskAccount.find_by!(nickname: "First")).not_to be_is_default
    end
  end

  describe "authorization" do
    it "will not let a user touch someone else's account" do
      other = User.create!(google_uid: "other", email: "bob@example.com")
      theirs = other.flodesk_accounts.create!(nickname: "Theirs", api_key: "fd_live_9999")

      sign_in_via_google

      expect { delete "/accounts/#{theirs.id}" }.not_to change(FlodeskAccount, :count)
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "DELETE /accounts/:id" do
    before { sign_in_via_google }

    it "removes the stored credentials" do
      stub_probe_ok
      connect

      expect { delete "/accounts/#{FlodeskAccount.last.id}" }.to change(FlodeskAccount, :count).by(-1)
    end
  end
end
