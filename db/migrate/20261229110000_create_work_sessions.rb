# Sessions de travail (lot 2 des postes, 29/12/2026) : à la connexion la personne choisit le
# poste qu'elle tient ; une ligne = une personne à un poste, d'une heure à une autre. C'est
# ce qui donnera le temps de travail par poste. `ended_at` vide = session en cours, qui
# s'arrête d'elle-même à la déconnexion automatique suivante (13h00, 17h00).
class CreateWorkSessions < ActiveRecord::Migration[8.1]
  def change
    create_table :work_sessions do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :post, null: false
      t.datetime :started_at, null: false
      t.datetime :ended_at
      t.timestamps
    end
    add_index :work_sessions, %i[user_id started_at]
  end
end
