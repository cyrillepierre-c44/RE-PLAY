# Droits sur les comptes (diapositive 21 du point de décision du 04/12/2026) : le chargé
# qualité gère les comptes et la matrice de compétences ; nommer un admin ou un chargé
# qualité reste réservé à l'admin.
class UserPolicy < ApplicationPolicy
  def disable?
    user.manager? && record != user
  end

  def enable?
    user.manager? && record != user
  end

  def toggle_admin?
    user.admin? && record != user
  end

  def toggle_quality_manager?
    user.admin?
  end

  def skills?
    user.manager?
  end

  def toggle_skill?
    user.manager?
  end

  class Scope < ApplicationPolicy::Scope
    def resolve
      raise Pundit::NotAuthorizedError unless user.manager?

      scope.all
    end
  end
end
