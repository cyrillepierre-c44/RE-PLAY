class PagePolicy < ApplicationPolicy
  # NOTE: Up to Pundit v2.3.1, the inheritance was declared as
  # `Scope < Scope` rather than `Scope < ApplicationPolicy::Scope`.
  # In most cases the behavior will be identical, but if updating existing
  # code, beware of possible changes to the ancestors:
  # https://gist.github.com/Burgestrand/4b4bc22f31c8a95c425fc0e30d7ef1f5

  class Scope < ApplicationPolicy::Scope
    # NOTE: Be explicit about which records you allow access to!

    def resolve
      scope.all
    end
  end

  def about_us?
    true
  end

  def onboarding?
    true
  end

  # Chacun voit ses propres résultats (à la place du tableau de bord complet).
  def my_results?
    user.present?
  end

  # Tableau de bord complet : chargé qualité et admin.
  def dashboard?
    user.lead?
  end

  # Réglages (objectifs, productivité), export, devis : admin seulement.
  def settings?
    user.chief?
  end

  def export_csv?
    user.chief?
  end

  def projet?
    user.chief?
  end

  # Procédure du contrôle qualité : ceux qui contrôlent.
  def control_procedure?
    user.can_control?
  end
end
