# Vrai prix du jouet, saisi par le contrôle qualité à la mise en vente. `price`
# reste le prix suggéré par l'IA, qui n'est plus modifiable à l'écran : on peut
# ainsi comparer les deux.
class AddRealPriceToToys < ActiveRecord::Migration[8.1]
  def change
    add_column :toys, :real_price, :decimal
  end
end
