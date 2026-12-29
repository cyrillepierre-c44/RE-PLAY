# Matrice de compétences (demandée par Cyrille le 29/12/2026) : une ligne = une personne peut
# tenir un poste (TRI, VALO, contrôle qualité, prix) pour une catégorie. Une case cochée dans
# la colonne d'un poste donne droit à ce poste. Chargé qualité (`users.quality_manager`) et
# admin ne dépendent pas d'une catégorie : ils peuvent tenir tous les postes.
class CreateSkills < ActiveRecord::Migration[8.1]
  def change
    create_table :skills do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.references :category, null: false, foreign_key: { on_delete: :cascade }
      t.string :post, null: false
      t.references :granted_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.timestamps
    end
    add_index :skills, %i[user_id category_id post], unique: true
    add_column :users, :quality_manager, :boolean, default: false, null: false
  end
end
