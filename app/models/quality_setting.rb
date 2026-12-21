# Objectifs qualité réglables par les admins (ligne unique).
class QualitySetting < ApplicationRecord
  validates :target_valo, :target_tri, numericality: { only_integer: true, in: 0..100 }
  validates :red_after_days, numericality: { only_integer: true, in: 1..30 }
  # En dessous de ce nombre de jouets contrôlés, pas de pourcentage affiché.
  validates :min_sample, numericality: { only_integer: true, in: 1..500 }

  # Emplacements de l'étagère des non-conformités : NC 1 … NC <nc_slots>.
  validates :nc_slots, numericality: { only_integer: true, in: 1..99 }

  def nc_slot_range = 1..nc_slots

  # ── Productivité (Productivity) ──────────────────────────────────────────
  # Cible de saturation (temps de gamme produit ÷ temps payé), pause par demi-journée,
  # part du temps de gamme comptée pour une reprise de jouet refusé, temps d'un jouet
  # jeté à la sortie de la caisse.
  validates :target_saturation, numericality: { only_integer: true, in: 1..200 }
  validates :break_minutes, numericality: { only_integer: true, in: 0..120 }
  validates :rework_percent, numericality: { only_integer: true, in: 0..100 }
  validates :discard_minutes, numericality: { greater_than_or_equal_to: 0, less_than: 1000 }

  # Horaires payés, en minutes depuis minuit : début, fin, puis déconnexion automatique
  # (un enregistrement fait entre la fin et la déconnexion prolonge le temps payé).
  TIMES = %i[am_start am_end am_cutoff pm_start pm_end pm_cutoff].freeze
  validate :times_in_order

  # Lecture / écriture au format « 08:30 » pour le formulaire.
  TIMES.each do |name|
    define_method("#{name}_time") { self[name].divmod(60).map { |part| part.to_s.rjust(2, "0") }.join(":") }
    define_method("#{name}_time=") do |value|
      hours, minutes = value.to_s.split(":").map(&:to_i)
      self[name] = value.to_s.match?(/\A\d{1,2}:\d{2}\z/) ? (hours * 60) + minutes : nil
    end
  end

  # Temps payé d'une demi-journée entière, pause retirée.
  def half_day_minutes(half) = (half == :am ? am_end - am_start : pm_end - pm_start) - break_minutes

  def self.current
    first || create!
  end

  private

  def times_in_order
    values = TIMES.map { |name| self[name] }
    return errors.add(:base, "Les horaires doivent être au format 08:30.") if values.any?(&:nil?)
    return if values.each_cons(2).all? { |before, after| before <= after } && values.last < 1440

    errors.add(:base, "Les horaires doivent se suivre : début, fin, déconnexion du matin, puis de l'après-midi.")
  end
end
