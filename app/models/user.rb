class User < ApplicationRecord
  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable,
         :lockable, :timeoutable

  has_many :skills, dependent: :destroy
  has_many :work_sessions, dependent: :destroy

  # Postes que la personne peut tenir. Une case cochée dans la colonne d'un poste suffit ;
  # admin et chargé qualité peuvent les tenir tous (aide, formation).
  def posts
    return Skill::POSTS.keys if admin? || quality_manager?

    Skill::POSTS.keys & skills.distinct.pluck(:post)
  end

  # Postes proposés à la connexion : ceux de la matrice, plus le rôle de la personne.
  def login_posts
    posts + (quality_manager? ? %w[charge_qualite] : []) + (admin? ? %w[admin] : [])
  end

  # ── Droits : ils suivent le poste tenu en ce moment (lot 3, 29/12/2026) ──
  # `current_post` est posé à chaque requête par ApplicationController, à partir de la
  # session de travail en cours ; sans poste, on ne peut rien faire d'autre que regarder
  # ses propres jouets. Tableau de référence : diapositive 21 du point de décision du
  # 04/12/2026. Un admin ou un chargé qualité qui aide à un poste d'atelier n'a que les
  # écrans de ce poste : il repasse à son poste pour le reste.
  attr_accessor :current_post

  def at?(*posts) = posts.map(&:to_s).include?(current_post.to_s)

  # Voit tout : tableau de bord complet, tous les jouets, comptes et matrice.
  def lead? = at?(:admin, :charge_qualite)
  # Ce qui reste réservé à l'admin : supprimer, exporter, réglages, nommer un admin.
  def chief? = at?(:admin)
  # Créer une caisse.
  def can_sort? = at?(:tri, :charge_qualite, :admin)
  # Sortir un jouet d'une caisse, le valoriser, le reprendre après un refus.
  def can_valorise? = at?(:valo, :admin)
  # Contrôler un jouet, le refuser.
  def can_control? = at?(:cq, :charge_qualite, :admin)
  # Fixer le prix d'un jouet accepté.
  def can_price? = at?(:prix, :charge_qualite, :admin)

  # Catégories ouvertes à la personne pour un poste : nil = toutes (admin et chargé
  # qualité tiennent tous les postes sans case cochée), sinon les cases cochées.
  def category_ids_for(post = current_post)
    return nil if admin? || quality_manager?

    (@category_ids_for ||= {})[post.to_s] ||= skills.where(post: post.to_s).pluck(:category_id)
  end

  def open_category?(category, post = current_post)
    ids = category_ids_for(post)
    ids.nil? || (category.present? && ids.include?(category.id))
  end

  def active_for_authentication?
    super && !disabled?
  end

  def inactive_message
    disabled? ? :disabled : super
  end

  # « Prénom Nom », tiré de l'adresse e-mail attribuée par Enjoué (prenom.nom@…), qui sert
  # d'identifiant : il n'y a pas d'autre champ de nom. Les prénoms composés gardent leur tiret.
  def full_name
    email.to_s.split("@").first.to_s.split(/[._]/).compact_blank
         .map { |part| part.split("-").map(&:capitalize).join("-") }.join(" ")
  end
end
