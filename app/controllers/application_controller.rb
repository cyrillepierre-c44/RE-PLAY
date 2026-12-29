class ApplicationController < ActionController::Base
  # Les listes n'affichent que PER_PAGE cartes à la fois : avec ~1 900 jouets en
  # attente (nov. 2026), tout afficher d'un coup demandait 5 s et 3,8 Mo.
  PER_PAGE = 48

  before_action :authenticate_user!
  before_action :enforce_auto_logout, :require_post, :set_current_post
  helper_method :current_work_session
  include Pundit::Authorization

  # Pas de only:/except: ici : lister une action absente d'un controller
  # (ex. index sur PagesController) déclenche raise_on_missing_callback_actions
  # en test — le dispatch se fait donc dans la méthode.
  after_action :verify_pundit_authorization, unless: :skip_pundit?

  rescue_from Pundit::NotAuthorizedError, with: :user_not_authorized

  protected

  # Un opérateur qui prend son poste traite d'abord ses revalorisations : s'il a
  # des jouets « CQ refusé » à sa charge, il arrive directement dessus.
  def after_sign_in_path_for(resource)
    if resource.is_a?(User) && !resource.admin? && Toy.review.held_by(resource).exists?
      toys_path(filter: "review")
    else
      super
    end
  end

  private

  # Poste que la personne tient en ce moment (nil si elle n'en a pas encore choisi).
  def current_work_session
    return unless user_signed_in?
    return @current_work_session if defined?(@current_work_session)

    @current_work_session = WorkSession.current_for(current_user)
  end

  # Tout le monde est déconnecté à 13h00 et 17h00 (réglages de productivité) : à la
  # reprise, chacun se reconnecte et choisit son poste. Seulement sur une page qu'on
  # ouvre : un formulaire envoyé à 13h01 est encore enregistré.
  def enforce_auto_logout
    return unless user_signed_in? && request.get? && !devise_controller?

    signed_in_at = session[:signed_in_at] ||= Time.current.to_i
    cutoff = WorkSession.cutoff_after(Time.zone.at(signed_in_at))
    return if cutoff > Time.current

    sign_out(current_user)
    # Sans cette ligne, une heure de connexion restée dans la session redéconnecterait
    # la personne juste après sa reconnexion (vu le 29/12/2026 sur un serveur lancé avant
    # l'ajout de config/initializers/work_sessions.rb).
    session.delete(:signed_in_at)
    redirect_to new_user_session_path,
                alert: "Déconnexion automatique de #{cutoff.strftime('%Hh%M')}. Reconnectez-vous pour continuer."
  end

  # Sans poste choisi, on passe d'abord par la fenêtre de choix. Une personne qui n'a
  # qu'un poste le prend d'office ; sans aucune case cochée, rien n'est demandé.
  def require_post
    return unless user_signed_in? && request.get? && request.format.html?
    return if devise_controller? || controller_name == "work_sessions" || request.xhr? || turbo_frame_request?

    posts = current_user.login_posts
    return if posts.empty? || current_work_session

    if posts.one?
      @current_work_session = WorkSession.start!(current_user, posts.first)
    else
      session[:after_post_path] = request.fullpath
      redirect_to post_choice_path
    end
  end

  # Les droits suivent le poste tenu (User#at?, policies).
  def set_current_post
    return unless user_signed_in?

    session = current_work_session
    session ||= WorkSession.last_open_for(current_user) unless request.get? || request.head?
    current_user.current_post = session&.post
  end

  def paginate(records)
    @total = records.is_a?(Array) ? records.size : records.count
    @pages = [(@total / PER_PAGE.to_f).ceil, 1].max
    @page = params[:page].to_i.clamp(1, @pages)
    offset = (@page - 1) * PER_PAGE
    records.is_a?(Array) ? records.slice(offset, PER_PAGE) || [] : records.offset(offset).limit(PER_PAGE).load
  end

  def user_not_authorized
    flash[:alert] = "Vous n'êtes pas autorisé à effectuer cette action."
    redirect_to(request.referer || root_path)
  end

  def verify_pundit_authorization
    if action_name == "index"
      verify_policy_scoped
    else
      verify_authorized
    end
  end

  def skip_pundit?
    devise_controller? || params[:controller] =~ /(^(rails_)?admin)|(^pages$)|(^qr_sessions$)/
  end
end
