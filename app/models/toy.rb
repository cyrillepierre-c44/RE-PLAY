class Toy < ApplicationRecord
  belongs_to :box
  belongs_to :category
  has_many :actions, as: :actionable
  has_many :users, through: :actions
  has_many :quality_checks, dependent: :destroy
  # operator : le valorisateur, à qui les non-conformités sont comptées.
  # assignee : la personne à qui un admin a confié le jouet (opérateur absent).
  belongs_to :operator, class_name: "User", optional: true
  belongs_to :assignee, class_name: "User", optional: true
  # priced_by : la personne du poste PRIX qui a fixé le vrai prix (priced_at : quand).
  belongs_to :priced_by, class_name: "User", optional: true
  # `:purge_later` (et non `:destroy`) est la valeur qui déclenche réellement
  # la suppression du fichier stocké (Cloudinary) quand le jouet est détruit ;
  # `:destroy` supprime seulement la ligne d'attachement et laissait le fichier
  # orphelin sur Cloudinary.
  has_one_attached :photo, dependent: :purge_later
  # Statuts : draft (brouillon) → pending (en attente de CQ) → pricing (accepté au
  # contrôle, prix à fixer par le poste PRIX) → market (prêt à la vente).
  # review = CQ refusé, à reprendre par l'opérateur ; arbitrage = refusé une 2e fois,
  # le chargé qualité ou un admin choisit la destination. Destinations finales en plus
  # de market : vrac (pièces pour compléter d'autres jouets), don, suppr (rebut).
  enum :status, { pending: "pending", market: "market", suppr: "suppr", review: "review", draft: "draft",
                  arbitrage: "arbitrage", vrac: "vrac", don: "don", pricing: "pricing" }
  include Draftable

  # Message posé dans admin_comment quand l'estimation IA est impossible (image refusée par
  # le filtre de sécurité du fournisseur) : la fiche affiche alors « prix à saisir » au lieu
  # du robot qui tourne, et l'opérateur fixe le prix à la main.
  # Valeur par défaut de `location` tant que le CQ n'a pas rangé le jouet.
  WAITING_LOCATION = "En attente de validation".freeze

  PRICING_BLOCKED_NOTE = "Prix IA impossible : image refusée par le filtre du fournisseur, prix à fixer à la main.".freeze

  def pricing_blocked? = admin_comment.to_s.include?(PRICING_BLOCKED_NOTE)

  def mark_pricing_blocked!
    return if pricing_blocked?

    note = [admin_comment.presence, PRICING_BLOCKED_NOTE].compact.join(" — ").first(255)
    update_columns(admin_comment: note, updated_at: Time.current)
  end

  # Un calcul a fini par réussir (photo ajoutée ou reprise) : la note « prix IA impossible » n'a plus lieu d'être.
  def clear_pricing_blocked!
    return unless pricing_blocked?

    note = admin_comment.sub(/(?: — )?#{Regexp.escape(PRICING_BLOCKED_NOTE)}/, "").presence
    update_columns(admin_comment: note, updated_at: Time.current)
  end
  after_initialize :set_default_status, if: :new_record?

  validates :status, presence: true
  validate :category_is_a_toy_category
  validate :discard_causes_are_known
  validates :real_price, numericality: { greater_than_or_equal_to: 0, message: "doit être un nombre" }, allow_nil: true
  # Photo obligatoire pour enregistrer le formulaire du jouet (`toys#update`, contexte `:form`),
  # décidé avec Cyrille le 30/11/2026 : environ un jouet par jour était enregistré sans photo,
  # donc sans prix IA. Pas une validation générale : les brouillons, les jouets écartés à
  # l'entrée et les anciennes fiches sans photo doivent rester enregistrables par ailleurs.
  validate :photo_is_present, on: :form

  # Jouets dont `user` a la charge : les siens, sauf ceux confiés à quelqu'un d'autre.
  scope :held_by, ->(user) { where("COALESCE(toys.assignee_id, toys.operator_id) = ?", user.id) }

  def holder = assignee || operator

  # « Les NC avant tout » : les jouets « CQ refusé » que cette personne doit reprendre
  # avant de sortir un nouveau jouet d'une caisse (cf. QualityCheck#blocking?).
  def self.blocking_rework_for(user)
    review.held_by(user).includes(:quality_checks).select { |toy| toy.open_check&.blocking? }
  end

  # Non-conformité en cours : le dernier refus du CQ, tant que le jouet est
  # « CQ refusé » ou « à arbitrer ».
  def open_check
    return unless review? || arbitrage?

    quality_checks.select(&:refused?).max_by(&:id)
  end

  def discard_cause_labels = QualityCause.discard_labels(discard_causes)
  scope :waiting, -> { where(status: %i[pending review]) }
  # Prix IA à (re)calculer : jouet en attente, avec photo, sans prix — sauf ceux marqués
  # « prix à saisir » (image refusée ou réponse sans chiffre) : les relancer ne change rien.
  scope :missing_price, lambda {
    waiting.where(price: nil).joins(:photo_attachment)
           .where("toys.admin_comment IS NULL OR toys.admin_comment NOT LIKE ?", "%#{sanitize_sql_like(PRICING_BLOCKED_NOTE)}%")
  }
  scope :validated, -> { where(status: :market) }
  scope :deleted, -> { where(status: :suppr) }
  scope :sold, -> { where(sold: true) }
  scope :available, -> { where(sold: false) }
  private

  def discard_causes_are_known
    unknown = Array(discard_causes) - QualityCause::DISCARD_KEYS
    errors.add(:discard_causes, "inconnues : #{unknown.join(', ')}") if unknown.any?
  end

  # « Grosses pièces » décrit une caisse, pas un jouet.
  def category_is_a_toy_category
    errors.add(:category, "doit être la catégorie du jouet") if category&.mixed?
    # Une catégorie retirée garde ses anciens jouets mais n'en reçoit plus.
    return unless category&.retired? && category_id_changed?

    errors.add(:category, "n'est plus utilisée : choisissez-en une autre")
  end

  # Un jouet déjà parti (vendu, jeté, vrac, don) ne peut plus être photographié.
  def photo_is_present
    return if photo.attached? || sold? || suppr? || vrac? || don?

    errors.add(:photo, "est obligatoire")
  end

  def set_default_status
    self.status ||= :pending
  end
end
