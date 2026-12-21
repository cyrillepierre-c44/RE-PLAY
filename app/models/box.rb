class Box < ApplicationRecord
  belongs_to :category
  has_many :actions, as: :actionable
  has_many :toys, dependent: :destroy

  enum :status, { pending: "pending", empty: "empty", suppr: "suppr", draft: "draft" }
  include Draftable

  after_initialize :set_default_status, if: :new_record?

  validates :status, presence: true
  validate :tri_checks_are_known

  # PROVISOIRE (11/12/2026) : les neuf vérifications du TRI ne sont plus exigées
  # pour enregistrer une caisse, le temps qu'un groupe de travail décide lesquelles
  # s'appliquent à chaque catégorie. Remettre `true` rétablit le blocage (bouton
  # verrouillé, refus côté serveur, cases rouges, texte de la procédure) ; refaire
  # alors la capture de la procédure : `bin/procedures-captures tri-etiquette`.
  TRI_CHECKS_REQUIRED = false

  # Les neuf vérifications du TRI ont-elles toutes été cochées ?
  def tri_checked? = (QualityCause::TRI_CHECK_KEYS - tri_checks).empty?
  scope :active, -> { where(status: :pending) }
  scope :deleted, -> { where(status: :suppr) }

  # Catégorie donnée par défaut à un jouet créé depuis cette caisse : celle de la
  # caisse, sauf pour une caisse mélangée (« Grosses pièces ») ou d'une catégorie
  # retirée (« Lego & Playmobil ») : chaque jouet a sa propre catégorie, à choisir
  # par l'opérateur.
  def toy_category
    category unless category&.mixed? || category&.retired?
  end

  private

  def tri_checks_are_known
    unknown = Array(tri_checks) - QualityCause::TRI_CHECK_KEYS
    errors.add(:tri_checks, "inconnues : #{unknown.join(', ')}") if unknown.any?
  end

  def set_default_status
    self.status ||= :pending
  end
end
