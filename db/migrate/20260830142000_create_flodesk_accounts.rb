class CreateFlodeskAccounts < ActiveRecord::Migration[8.1]
  def change
    create_table :flodesk_accounts do |t|
      t.references :user, null: false, foreign_key: true, index: true
      t.string   :nickname,      null: false
      t.text     :api_key,       null: false
      t.string   :api_key_last4, null: false
      t.boolean  :is_default,    null: false, default: false
      t.datetime :verified_at
      t.datetime :revoked_at

      t.timestamps
    end

    add_index :flodesk_accounts, %i[user_id nickname], unique: true

    # Makes "exactly one default per user" a database invariant rather than a
    # callback, so two concurrent "make this default" requests cannot both win.
    add_index :flodesk_accounts, :user_id,
      unique: true,
      where: "is_default",
      name: "index_flodesk_accounts_on_single_default_per_user"
  end
end
