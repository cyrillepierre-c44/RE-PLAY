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
  # ── Connexion par QR code (en plus du mot de passe) ─────────────────────
  # Le QR code porte un jeton personnel sans rapport avec le mot de passe : changer de mot de
  # passe ne le change pas. Seule son empreinte est en base, donc il n'est affiché qu'à sa
  # création ; le refaire annule l'ancien. Pas de QR code pour un admin ni pour le chargé
  # qualité (décidé par Cyrille le 29/12/2026 : une carte perdue donnerait tous les droits).
  before_save { self.qr_token_digest = self.qr_created_at = nil unless qr_allowed? }

  def self.qr_digest(token) = Digest::SHA256.hexdigest(token.to_s)

  # La personne à qui appartient ce jeton, si elle peut se connecter (compte actif, ni admin ni chargé qualité).
  def self.find_by_qr_token(token)
    return if token.blank?

    user = find_by(qr_token_digest: qr_digest(token))
    user if user&.qr_allowed? && user.active_for_authentication?
  end

  # Cartes QR code par page A4 en portrait (4 colonnes × 6 rangées de 48,5 × 46,8 mm).
  QR_CARDS_PER_PAGE = 24

  def qr_allowed? = !admin? && !quality_manager?
  def qr_code? = qr_token_digest.present?

  # Crée (ou refait) le jeton et le renvoie : c'est la seule fois où on peut le lire.
  def create_qr_token!
    raise ArgumentError, "Pas de QR code pour un admin ni pour le chargé qualité" unless qr_allowed?

    token = SecureRandom.urlsafe_base64(32)
    update!(qr_token_digest: self.class.qr_digest(token), qr_created_at: Time.current)
    token
  end

  def revoke_qr_token! = update!(qr_token_digest: nil, qr_created_at: nil)

  def full_name
    email.to_s.split("@").first.to_s.split(/[._]/).compact_blank
         .map { |part| part.split("-").map(&:capitalize).join("-") }.join(" ")
  end
end
