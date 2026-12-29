# Connexion par QR code, en plus du mot de passe (lot 6 des postes, 29/12/2026). On ne garde
# que l'empreinte du jeton : le QR code n'est affiché qu'une fois, à sa création, et ne
# dépend pas du mot de passe.
class AddQrLoginToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :qr_token_digest, :string
    add_column :users, :qr_created_at, :datetime
    add_index :users, :qr_token_digest, unique: true
  end
end
