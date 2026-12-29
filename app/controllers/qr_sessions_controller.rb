# Connexion par QR code, en plus du mot de passe. Le QR code contient l'adresse de cette page
# suivie du jeton après un « # » : cette partie ne part jamais dans l'adresse demandée au
# serveur (ni journal Heroku, ni historique), c'est la page qui la lit et l'envoie en POST.
class QrSessionsController < ApplicationController
  skip_before_action :authenticate_user!, :enforce_auto_logout, :require_post, :set_current_post
  rate_limit to: 10, within: 1.minute, only: :create,
             with: -> { redirect_to qr_login_path, alert: "Trop d'essais. Réessayez dans une minute." }

  def new; end

  def create
    user = User.find_by_qr_token(params[:token])
    unless user
      return redirect_to qr_login_path, status: :see_other,
                                        alert: "Ce QR code ne marche pas ou plus. Demandez-en un nouveau au chargé qualité."
    end

    sign_out(current_user) if user_signed_in? && current_user != user # téléphone prêté : on change de personne
    sign_in(:user, user)
    redirect_to after_sign_in_path_for(user), status: :see_other
  end
end
