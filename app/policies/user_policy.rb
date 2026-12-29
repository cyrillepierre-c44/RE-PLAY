# Droits sur les comptes (diapositive 21 du point de décision du 04/12/2026) : le chargé
# qualité gère les comptes et la matrice de compétences ; nommer un admin ou un chargé
# qualité reste réservé à l'admin.
class UserPolicy < ApplicationPolicy
  def disable?
    user.lead? && record != user
  end

  def enable?
    user.lead? && record != user
  end

  def toggle_admin?
    user.chief? && record != user
  end

  def toggle_quality_manager?
    user.chief?
  end

  # QR code de connexion : créé, imprimé, refait ou supprimé par le chargé qualité ou
  # l'admin ; jamais pour un compte admin.
  def qr_code? = user.lead? && record.qr_allowed?
  def create_qr_code? = qr_code?
  def destroy_qr_code? = qr_code?
  def qr_codes? = user.lead?

  def skills?
    user.lead?
  end

  def toggle_skill?
    user.lead?
  end

  class Scope < ApplicationPolicy::Scope
    def resolve
      raise Pundit::NotAuthorizedError unless user.lead?

      scope.all
    end
  end
end
