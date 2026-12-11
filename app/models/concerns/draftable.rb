# Brouillon : le numéro (id) d'un jouet ou d'une caisse est réservé dès le début
# de la création, pour que plusieurs personnes puissent étiqueter en parallèle.
# Tant que le formulaire n'a pas été enregistré une première fois, la fiche reste
# en statut `draft` : elle ne compte nulle part, seul son créateur (et l'admin) la
# voit, « à terminer ». La flèche retour du formulaire la supprime (fausse manip),
# et les brouillons oubliés sont purgés au bout de DRAFT_WORKING_DAYS jours ouvrés (PurgeDraftsJob).
module Draftable
  extend ActiveSupport::Concern

  # Durée de vie d'un brouillon, en jours ouvrés (lundi–vendredi) : créé un lundi, il est
  # supprimé dans la nuit de mercredi à jeudi ; créé un vendredi, dans celle de mardi à mercredi.
  # 7 jours calendaires jusqu'au 11/12/2026 : le bandeau « À terminer » d'un admin comptait
  # alors 34 brouillons sans photo laissés par 10 personnes en quatre jours.
  DRAFT_WORKING_DAYS = 3

  included do
    scope :stale_drafts, -> { draft.where(created_at: ...WorkingDays.cutoff(DRAFT_WORKING_DAYS)) }
  end

  class_methods do
    def purge_stale_drafts!
      stale_drafts.to_a.each(&:discard_draft!).size
    end
  end

  # Suppression définitive (fiche + historique) : un brouillon n'a jamais existé
  # pour l'atelier. Refusée pour tout autre statut, qui passe par la corbeille.
  def discard_draft!
    raise ArgumentError, "#{self.class.name} ##{id} n'est pas un brouillon" unless draft?

    transaction do
      Action.where(actionable: self).delete_all
      destroy!
    end
  end
end
