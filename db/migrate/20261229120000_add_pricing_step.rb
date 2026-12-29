# Étape PRIX séparée du contrôle qualité (lot 3 des postes, 29/12/2026) : le contrôle
# accepte ou refuse, puis le poste PRIX fixe le vrai prix (nouveau statut de jouet
# `pricing`, « Prix à fixer » — `toys.status` est un texte, pas de colonne à changer).
# `quality_checks.stage` dit à quelle étape le contrôle a été fait (`cq` ou `prix`) : un
# refus au PRIX renvoie le jouet au valoriste comme un refus du contrôle qualité.
class AddPricingStep < ActiveRecord::Migration[8.1]
  def change
    add_column :quality_checks, :stage, :string, default: "cq", null: false
    add_column :toys, :priced_at, :datetime
    add_reference :toys, :priced_by, foreign_key: { to_table: :users, on_delete: :nullify }
  end
end
