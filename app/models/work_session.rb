# Une personne à un poste, d'une heure à une autre. Créée par le choix du poste à la
# connexion (ou par le bouton de la barre du haut), fermée par un changement de poste, la
# déconnexion, ou d'elle-même à la déconnexion automatique suivante.
class WorkSession < ApplicationRecord
  # Les quatre postes de la matrice de compétences, plus les deux rôles sans catégorie.
  # Clé => [libellé du client, icône]. Les clés sont en base : ne pas les renommer.
  POSTS = Skill::POSTS.merge(
    "charge_qualite" => ["CHARGE QUALITE", "fa-user-shield"],
    "admin" => ["ADMIN", "fa-user-gear"]
  ).freeze

  belongs_to :user

  validates :post, inclusion: { in: POSTS.keys }
  validates :started_at, presence: true

  def self.label(post) = POSTS.fetch(post).first
  def self.icon(post) = POSTS.fetch(post).last

  # Heure de la déconnexion automatique qui suit `time` (réglages de productivité :
  # 13h00 et 17h00), minuit s'il n'y en a plus ce jour-là.
  def self.cutoff_after(time, setting = QualitySetting.current)
    day = time.in_time_zone.beginning_of_day
    [setting.am_cutoff, setting.pm_cutoff].map { |minutes| day + minutes.minutes }.find { |cutoff| cutoff > time } ||
      (day + 1.day)
  end

  # Session en cours de la personne : ouverte, et pas encore passée par une déconnexion
  # automatique. Lue en base, pas dans le cookie : la même sur le téléphone et l'ordinateur.
  def self.current_for(user, now = Time.current)
    session = where(user: user, ended_at: nil).order(:started_at).last
    session if session && cutoff_after(session.started_at) > now
  end

  # Poste d'un formulaire envoyé juste après la déconnexion automatique : la dernière
  # session encore ouverte du jour, même si son heure de fin est passée.
  def self.last_open_for(user, now = Time.current)
    where(user: user, ended_at: nil, started_at: now.beginning_of_day..).order(:started_at).last
  end

  def self.start!(user, post, now = Time.current)
    transaction do
      close_all!(user, now)
      create!(user: user, post: post, started_at: now)
    end
  end

  # Une session oubliée ouverte ne dure jamais au-delà de la déconnexion automatique.
  def self.close_all!(user, now = Time.current)
    where(user: user, ended_at: nil).find_each do |session|
      session.update!(ended_at: [now, cutoff_after(session.started_at)].min)
    end
  end

  # Fin réelle ou prévue, pour compter le temps passé au poste.
  def ends_at = ended_at || self.class.cutoff_after(started_at)
end
