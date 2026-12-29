# Choix du poste : fenêtre affichée à la connexion, et par le bouton de la barre du haut
# pour changer de poste en cours de journée.
class WorkSessionsController < ApplicationController
  def new
    @posts = current_user.login_posts
    return redirect_to root_path if @posts.empty?

    @current = current_work_session&.post
  end

  def create
    post = params[:post].to_s
    return redirect_to post_choice_path, alert: "Ce poste ne vous est pas ouvert." unless current_user.login_posts.include?(post)

    WorkSession.start!(current_user, post) unless current_work_session&.post == post
    redirect_to session.delete(:after_post_path) || root_path, status: :see_other
  end

  private

  # Chacun ne choisit que pour lui-même, parmi ses postes : rien à demander à Pundit.
  def skip_pundit? = true
end
