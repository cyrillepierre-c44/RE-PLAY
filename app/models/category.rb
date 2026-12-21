class Category < ApplicationRecord
  has_many :boxes, dependent: :destroy

  # `mixed` : catégorie de caisse qui mélange plusieurs catégories de jouets
  # (« Grosses pièces » : les jouets encombrants partagent un même roll).
  # Elle se choisit pour une caisse, jamais pour un jouet.
  #
  # `retired` : catégorie qu'on ne propose plus (« Lego & Playmobil », remplacée le 21/12/2026
  # par Playmobil, Petites briques LEGO, Briques : Mega Bloks, Abrick et Briques : Duplo).
  # Elle n'est jamais supprimée — ses caisses partiraient avec elle (`dependent: :destroy`) —
  # et garde ses jouets déjà vendus ou jetés. Un jouet sorti d'une de ses caisses n'hérite
  # d'aucune catégorie : l'opérateur choisit, comme pour « Grosses pièces ».
  scope :selectable, -> { where(retired: false) } # pour une caisse
  scope :for_toys, -> { where(mixed: false, retired: false) } # pour un jouet

  # Temps de gamme : minutes de travail qu'un jouet de cette catégorie doit demander à la
  # valorisation, saisi par un admin (réglages du tableau de bord). Vide = non renseigné.
  validates :gamme_minutes, numericality: { greater_than: 0, less_than: 1000 }, allow_nil: true

  # Familles de catégories : seize couleurs ne se distinguent pas sur un graphique, sept oui.
  # Clé => [libellé, motif sur le nom de la catégorie]. L'ordre fixe la couleur (Productivity).
  FAMILIES = {
    "livres" => ["Livres", /\Alivres/i],
    "societe" => ["Jeux de société", /société/i],
    "puzzle" => ["Puzzle et loisirs créatifs", /puzzle/i],
    "construction" => ["Construction, Lego et Playmobil", /construction|lego|playmobil|brique|duplo/i],
    "premier_age" => ["Premier âge, peluches et doudous", /premier âge|peluche/i],
    "imitation" => ["Imitation, figurines, poupons, déguisements", /imitation|figurine|poupon|déguisement/i],
    "vehicules" => ["Véhicules et jeux d'extérieur", /véhicule|extérieur/i]
  }.freeze

  def self.family_key(name) = FAMILIES.find { |_, (_, pattern)| name.to_s.match?(pattern) }&.first

  # Valeurs PROVISOIRES du 21/12/2026, en attendant les essais de Cyrille puis le chantier
  # chronométrage : calées pour que l'atelier soit proche de la cible de 80 % en décembre 2026
  # (environ six fois l'écart médian entre deux fiches). Elles ne mesurent rien.
  PROVISIONAL_GAMMES = { /\Alivres/i => 15, /peluche/i => 20, /puzzle/i => 30,
                         /lego|playmobil|brique|duplo|poupon|premier âge|véhicule/i => 35,
                         /figurine|déguisement|imitation/i => 40, /extérieur/i => 45, /société 7/i => 50,
                         /société 0/i => 55, /société 12/i => 60, /construction/i => 75 }.freeze

  def self.fill_provisional_gammes!
    for_toys.where(gamme_minutes: nil).find_each do |category|
      minutes = PROVISIONAL_GAMMES.find { |pattern, _| category.name.to_s.match?(pattern) }&.last
      category.update_columns(gamme_minutes: minutes) if minutes
    end
  end
end
