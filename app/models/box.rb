class Box < ApplicationRecord
  belongs_to :category
  has_many :actions, as: :actionable
  has_many :toys, dependent: :destroy

  enum :status, { pending: "pending", empty: "empty", suppr: "suppr", draft: "draft" }
  include Draftable

  after_initialize :set_default_status, if: :new_record?

  validates :status, presence: true
  validate :tri_checks_are_known
  validate :category_is_still_offered

  # Une catégorie retirée (« Lego & Playmobil ») garde ses anciennes caisses mais n'en reçoit plus.
  def category_is_still_offered
    return unless category&.retired? && category_id_changed?

    errors.add(:category, "n'est plus utilisée : choisissez-en une autre")
  end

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
  # par l'opérateur. Même chose pour une caisse de construction remplie avant le
  # découpage en cinq catégories (`CONSTRUCTION_SPLIT_AT`) : elle peut mélanger
  # Playmobil, LEGO, Duplo, Mega Bloks et autres jeux de construction (Cyrille,
  # 21/12/2026 — 29 caisses en cours ce jour-là ; la règle s'éteint quand elles sont vides).
  CONSTRUCTION_SPLIT_AT = Time.zone.local(2026, 12, 22)

  # Caisses où la personne peut sortir un jouet à son poste VALO : celles de ses catégories
  # cochées, plus celles qui ne donnent pas de catégorie au jouet (« Grosses pièces »,
  # catégorie retirée, construction d'avant le découpage) — là, c'est le formulaire du
  # jouet qui ne propose que ses catégories.
  scope :open_to, lambda { |user|
    ids = user.category_ids_for("valo")
    next all if ids.nil?

    construction = Category.all.select { |category| Category.family_key(category.name) == "construction" }.map(&:id)
    where(category_id: ids)
      .or(where(category_id: Category.where(mixed: true).or(Category.where(retired: true)).select(:id)))
      .or(where(category_id: construction).where(created_at: ...CONSTRUCTION_SPLIT_AT))
  }

  def open_to?(user) = toy_category.nil? || user.open_category?(category, "valo")

  def toy_category
    category unless category&.mixed? || category&.retired? || before_construction_split?
  end

  def before_construction_split?
    created_at.present? && created_at < CONSTRUCTION_SPLIT_AT && Category.family_key(category&.name) == "construction"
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
