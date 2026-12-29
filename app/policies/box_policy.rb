# Droits sur les caisses : créer une caisse est le travail du poste TRI (User#can_sort?).
class BoxPolicy < ApplicationPolicy
  class Scope < ApplicationPolicy::Scope
    # Au poste VALO, les caisses des catégories non cochées n'apparaissent pas.
    def resolve
      user.at?(:valo) ? scope.open_to(user) : scope.all
    end
  end

  def index?
    true
  end

  def show?
    true
  end

  def new?
    user.can_sort?
  end

  # La catégorie doit être cochée pour le TRI : vérifié par le contrôleur, qui le dit
  # dans le formulaire (BoxesController#category_open?).
  def create?
    user.can_sort?
  end

  def edit?
    update?
  end

  def update?
    user.chief? || (user.can_sort? && involved?)
  end

  def destroy?
    update?
  end

  # Tout le monde peut marquer une caisse vide, ou la remettre en cours en cas de fausse
  # manip (demandé par Cyrille le 21/12/2026). En pratique ce n'est pas toujours le créateur
  # de la caisse : c'est le valoriste qui sort le dernier jouet, ou un opérateur du TRI qui
  # vient chercher les caisses vides dans l'atelier de valorisation. Avant, seuls le créateur,
  # la personne du dernier jouet et les admins le pouvaient. Le journal garde qui l'a fait.
  # Un brouillon n'est pas encore une caisse.
  def toggle_empty?
    !record.draft?
  end

  def restore?
    update?
  end

  private

  def involved?
    record.actions.where(user: user).any?
  end
end
