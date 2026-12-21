class BoxPolicy < ApplicationPolicy
  # NOTE: Up to Pundit v2.3.1, the inheritance was declared as
  # `Scope < Scope` rather than `Scope < ApplicationPolicy::Scope`.
  # In most cases the behavior will be identical, but if updating existing
  # code, beware of possible changes to the ancestors:
  # https://gist.github.com/Burgestrand/4b4bc22f31c8a95c425fc0e30d7ef1f5

  class Scope < ApplicationPolicy::Scope
    def resolve
      scope.all
    end
  end

  def index?
    true
  end

  def show?
    true
  end

  def new?
    true
  end

  def create?
    true
  end

  def edit?
    update?
  end

  def update?
    user.admin? || record.actions.where(user: user).any?
  end

  def destroy?
    user.admin? || record.actions.where(user: user).any?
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
    user.admin? || record.actions.where(user: user).any?
  end
end
