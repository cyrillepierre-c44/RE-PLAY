class UsersController < ApplicationController
  before_action :require_manager!
  before_action :set_user, only: %i[skills toggle_skill toggle_quality_manager qr_code create_qr_code destroy_qr_code]

  def index
    @users = policy_scope(User).includes(:skills).order(
      Arel.sql("CASE WHEN disabled = true THEN 2 WHEN admin = true THEN 0 ELSE 1 END"),
      created_at: :desc
    )
  end

  def disable
    @user = User.find(params[:id])
    authorize @user
    @user.update!(disabled: true)
    redirect_to users_path, notice: "Compte désactivé.", status: :see_other
  end

  def enable
    @user = User.find(params[:id])
    authorize @user
    @user.update!(disabled: false)
    redirect_to users_path, notice: "Compte réactivé.", status: :see_other
  end

  def toggle_admin
    @user = User.find(params[:id])
    authorize @user
    @user.update!(admin: !@user.admin?)
    notice = @user.admin? ? "#{@user.email} est maintenant administrateur." : "Droits administrateur retirés à #{@user.email}."
    redirect_to users_path, notice: notice, status: :see_other
  end

  def toggle_quality_manager
    @user.update!(quality_manager: !@user.quality_manager?)
    notice = @user.quality_manager? ? "#{@user.full_name} est maintenant chargé qualité." : "#{@user.full_name} n'est plus chargé qualité."
    redirect_to users_path, notice: notice, status: :see_other
  end

  # ── QR codes de connexion ───────────────────────────────────────────────
  # Page d'une personne : créer, refaire ou supprimer son QR code.
  def qr_code; end

  # Crée (ou refait) le QR code et affiche le badge à imprimer : la seule fois où il est
  # visible. Pas de redirection, donc formulaire sans Turbo.
  def create_qr_code
    @badges = [[@user, @user.create_qr_token!]]
    Rails.logger.info("[QR code] #{current_user.email} a créé le QR code de #{@user.email}")
    render :qr_badges
  end

  def destroy_qr_code
    @user.revoke_qr_token!
    Rails.logger.info("[QR code] #{current_user.email} a supprimé le QR code de #{@user.email}")
    redirect_to qr_code_user_path(@user), notice: "QR code supprimé : il ne marche plus.", status: :see_other
  end

  # Planche de cartes à imprimer, plastifier et découper : les personnes actives qui n'ont pas
  # encore de QR code, ou toutes avec `all=1` (les anciens QR codes ne marchent alors plus).
  # Ni admin (pas de QR code) ni chargé qualité (sa carte se fait depuis sa page).
  def create_qr_codes
    authorize User, :qr_codes?
    users = User.where(admin: false, quality_manager: false, disabled: false).order(:email)
    users = users.where(qr_token_digest: nil) unless params[:all] == "1"
    @badges = users.map { |user| [user, user.create_qr_token!] }
    kind = params[:all] == "1" ? "tous refaits" : "manquants"
    Rails.logger.info("[QR code] #{current_user.email} a créé #{@badges.size} QR codes (#{kind})")
    return redirect_to users_path, notice: "Tout le monde a déjà son QR code.", status: :see_other if @badges.empty?

    render :qr_badges
  end

  # Matrice de compétences d'une personne : catégories en lignes, postes en colonnes.
  def skills
    @categories = Skill.categories
    @checked = @user.skills.pluck(:category_id, :post).to_set
  end

  # Coche ou décoche une case (`category_id` + `post`), ou toute une colonne (`post` seul :
  # tout cocher s'il manque une case, tout décocher sinon).
  def toggle_skill
    post = params[:post].to_s
    return head :unprocessable_entity unless Skill::POSTS.key?(post)

    categories = Skill.categories.select { |category| Skill.offered?(category, post) }
    categories = categories.select { |category| category.id == params[:category_id].to_i } if params[:category_id].present?
    return head :unprocessable_entity if categories.empty?

    existing = @user.skills.where(post: post, category_id: categories.map(&:id))
    if existing.count == categories.size
      existing.destroy_all
      log_skill("a décoché", post, categories)
    else
      (categories.map(&:id) - existing.pluck(:category_id)).each do |category_id|
        @user.skills.create!(post: post, category_id: category_id, granted_by: current_user)
      end
      log_skill("a coché", post, categories)
    end
    redirect_to skills_user_path(@user), status: :see_other
  end

  private

  def set_user
    @user = User.find(params[:id])
    authorize @user
  end

  # Pas de ligne dans `actions` : toute action y compte comme une demi-journée de présence
  # dans le calcul de la saturation (Productivity).
  def log_skill(verb, post, categories)
    Rails.logger.info("[Matrice] #{current_user.email} #{verb} #{Skill.label(post)} pour #{@user.email} : " \
                      "#{categories.map(&:name).join(', ')}")
  end

  def require_manager!
    redirect_to root_path, alert: "Accès réservé aux administrateurs et au chargé qualité." unless current_user&.lead?
  end
end
