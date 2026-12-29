# Une case cochée de la matrice de compétences : `user` peut tenir le poste `post` pour la
# catégorie `category`. `granted_by` garde qui a coché la case.
class Skill < ApplicationRecord
  # Clé => [libellé du client, icône]. Les clés sont en base : ne pas les renommer.
  POSTS = {
    "tri" => ["TRI", "fa-box-open"],
    "valo" => ["VALO", "fa-wand-magic-sparkles"],
    "cq" => ["CONTROLE QUALITE", "fa-clipboard-check"],
    "prix" => ["PRIX", "fa-tag"]
  }.freeze

  belongs_to :user
  belongs_to :category
  belongs_to :granted_by, class_name: "User", optional: true

  validates :post, inclusion: { in: POSTS.keys }
  validates :post, uniqueness: { scope: %i[user_id category_id] }
  validate :category_fits_post

  def self.label(post) = POSTS.fetch(post).first
  def self.icon(post) = POSTS.fetch(post).last

  # Catégories de la matrice, par ordre alphabétique : celles qu'on propose encore.
  # Les nombres sont comparés comme des nombres (« 7 à 11 ans » avant « 12 ans et + »).
  def self.categories
    Category.selectable.sort_by do |category|
      I18n.transliterate(category.name.to_s).downcase.gsub(/\d+/) { |number| number.rjust(3, "0") }
    end
  end

  # « Grosses pièces » ne se choisit que pour une caisse : seul le TRI la connaît.
  def self.offered?(category, post) = post == "tri" || !category.mixed?

  private

  def category_fits_post
    return if category.nil? || post.blank? || self.class.offered?(category, post)

    errors.add(:category, "ne concerne que le TRI")
  end
end
