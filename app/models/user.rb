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

  # Peut cocher et décocher la matrice de compétences et gérer les comptes.
  def manager? = admin? || quality_manager?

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
