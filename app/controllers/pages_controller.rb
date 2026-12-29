require "csv"

class PagesController < ApplicationController
  skip_before_action :authenticate_user!,
                     only: %i[home mentions_legales confidentialite cgu aide]

  def home
  end

  def about_us
    authorize :page, :about_us?
  end

  def onboarding
    authorize :page, :onboarding?
  end

  def enjoue
  end

  # Procédures consultables dans l'appli et imprimables en PDF. `post:` = procédure d'un
  # poste : lisible par qui a ce poste coché dans sa matrice, quel que soit son poste du
  # moment ; `lead: true` = chargé qualité et admin seulement ; sinon pour tous. Le chargé
  # qualité et l'admin lisent tout (décidé par Cyrille le 29/12/2026).
  PROCEDURES = {
    "connexion" => { title: "Me connecter", icon: "fa-right-to-bracket", template: "connexion",
                     summary: "Mot de passe ou QR code, choisir mon poste, déconnexion automatique." },
    "tri" => { title: "Tri", icon: "fa-boxes-stacked", post: "tri", template: "tri",
               summary: "Ce qu'on met dans une caisse, la créer, l'étiqueter, la récupérer vide." },
    "valorisation" => { title: "Valorisation", icon: "fa-hands-holding-child", post: "valo", template: "valorisation",
                        summary: "Reprendre un jouet refusé, écarter un jouet, jouets à terminer." },
    "controle-qualite" => { title: "Contrôle qualité", icon: "fa-magnifying-glass", post: "cq", template: "controle_qualite",
                            summary: "Accepter ou refuser, causes, 2e tour, arbitrage, réattribution." },
    "prix" => { title: "Prix", icon: "fa-tag", post: "prix", template: "prix",
                summary: "La liste « Prix à fixer », fixer le prix, refuser un jouet." },
    "tableau-de-bord" => { title: "Tableau de bord", icon: "fa-chart-bar", lead: true, template: "tableau_de_bord",
                           summary: "Lire les indicateurs, aller au détail, régler les objectifs." }
  }.freeze

  def procedures
    authorize :page, :onboarding?
    @procedures = PROCEDURES.select { |_, procedure| readable_procedure?(procedure) }
  end

  def procedure
    return redirect_to(procedure_path("valorisation"), status: :moved_permanently) if params[:slug] == "operateur" # ancien nom

    procedure = PROCEDURES[params[:slug]] or raise ActiveRecord::RecordNotFound
    authorize :page, :onboarding?
    raise Pundit::NotAuthorizedError unless readable_procedure?(procedure)

    render "pages/procedures/#{procedure[:template]}"
  end

  def cyrille_pierre
  end

  def marc_thomas
  end

  def loic_laplagne
  end

  def mentions_legales
  end

  def confidentialite
  end

  def cgu
  end

  def aide
  end

  def export_csv
    authorize :page, :export_csv?
    @period      = params[:period].presence || "prev_day"
    @type_filter = params[:type].presence
    @category_id = params[:category_id].presence
    @user_id     = params[:user_id].presence
    @start_date  = params[:start_date].presence
    @end_date    = params[:end_date].presence
    actions = filtered_actions.order(created_at: :desc).includes(:user).preload(:actionable)

    csv_data = CSV.generate(headers: true, col_sep: ";") do |csv|
      csv << ["Date", "Utilisateur", "Rôle", "Type", "Action", "Objet"]
      actions.each do |action|
        action_label = if action.content&.include?("créé") then "Création"
                       elsif action.content&.include?("modifié") || action.content&.include?("updaté") then "Mise à jour"
                       elsif action.content&.include?("passé") then "Validation"
                       elsif action.content&.include?("supprimé") then "Suppression"
                       else "Autre"
                       end
        type  = action.actionable_type == "Toy" ? "Jouet" : "Caisse"
        role  = action.user&.admin ? "Admin" : "Utilisateur"
        prefix = action.actionable_type == "Toy" ? "J" : "C"
        objet = "#{prefix}#{action.actionable_id}"
        csv << [
          action.created_at.strftime("%d/%m/%Y %H:%M"),
          action.user&.email.to_s.split("@").first,
          role,
          type,
          action_label,
          objet
        ]
      end
    end

    filename = "journal_actions_#{Date.current.strftime('%Y%m%d')}.csv"
    send_data "\xEF\xBB\xBF#{csv_data}",
              filename: filename,
              type: "text/csv; charset=utf-8",
              disposition: "attachment"
  end

  def projet
    authorize :page, :projet?
    if params[:devis]
      @devis = ProjetLevier::DEVIS_FIGES.fetch(params[:devis]) { raise ActiveRecord::RecordNotFound }
      @leviers = ProjetLevier.figes(@devis)
      return
    end
    @leviers = ProjetLevier.all.index_by { |l| [l.module_code, l.numero] }
    { "A" => 1..5, "B" => 1..5, "C" => 1..5, "D" => 1..2 }.each do |mod, nums|
      nums.each do |num|
        unless @leviers[[mod, num]]
          lev = ProjetLevier.create!(module_code: mod, numero: num)
          @leviers[[mod, num]] = lev
        end
      end
    end
  end

  def dashboard
    return my_results unless policy(:page).dashboard?

    authorize :page, :dashboard?
    @period      = params[:period].presence || "prev_day"
    @type_filter = params[:type].presence
    @category_id = params[:category_id].presence
    @user_id     = params[:user_id].presence
    @actions     = filtered_actions
    @quality = QualityDashboard.new(period_range)
    @productivity = Productivity.new(period_range)
    @recent_actions = @actions.order(created_at: :desc).limit(100)
    @categories     = Category.all
    @users          = User.order(:email)
  end

  # Détail d'un chiffre du volet qualité (clic sur une barre, un point, une case) :
  # liste des jouets avec les commentaires du CQ et de l'opérateur, dans un turbo-frame.
  def quality_detail
    if policy(:page).dashboard?
      authorize :page, :dashboard?
    else
      # Hors chargé qualité et admin : seulement ses propres chiffres.
      authorize :page, :my_results?
      params[:operator_id] = current_user.id.to_s
      params[:scope] = nil unless params[:scope] == "saturation"
      %i[cause sorter_id week lost chart].each { |key| params.delete(key) }
    end
    @period = params[:period].presence || "prev_day"
    @quality = QualityDashboard.new(period_range)
    if params[:scope] == "saturation" # saturation d'une personne, jour après jour
      @saturation = Productivity.new(period_range).person(params[:operator_id])
      @title = "Saturation de #{@saturation[:name]}, jour après jour"
      @rows = []
    elsif params[:scope] == "chart" # graphique par catégorie (zone rouge d'une carte, barre d'une personne)
      @charts = @quality.chart_group(params[:chart], operator_id: params[:operator_id])
      @title = @charts[:title]
      @rows = []
    else
      @title, @rows = @quality.detail(params.permit(:scope, :cause, :operator_id, :sorter_id, :week, :lost))
    end
    render layout: false
  end

  # Pastilles de période du tableau de bord, dans l'ordre d'affichage : clé => [pastille, nom en clair].
  # « 4 semaines » a été retiré le 11/12/2026 (remplacé par semaine / mois, en cours et précédent).
  PERIODS = { "today" => ["Aujourd'hui", "Aujourd'hui"], "prev_day" => ["Hier", "Dernier jour ouvré"],
              "week" => ["Cette semaine", "Semaine en cours"], "last_week" => ["Semaine dernière", "Semaine dernière"],
              "month" => ["Ce mois", "Mois en cours"], "last_month" => ["Mois dernier", "Mois dernier"],
              "custom" => ["Dates libres", "Dates libres"] }.freeze
  helper_method def period_pills = PERIODS.transform_values(&:first)

  # Période en clair, pour l'en-tête des documents imprimés.
  def period_label
    range = period_range
    first, last = [range.begin, range.end].map { |time| time.strftime("%d/%m/%Y") }
    dates = first == last ? "le #{first}" : "du #{first} au #{last}"
    "#{PERIODS.fetch(@period, ['', 'Dernier jour ouvré']).last} · #{dates}"
  end
  helper_method :period_label

  private

  # « Mes résultats » : ce que voit une personne qui n'est ni chargé qualité ni admin à la
  # place du tableau de bord — ses propres performances, jamais celles des autres
  # (demandé par Cyrille le 29/12/2026).
  def my_results
    authorize :page, :my_results?
    @period = params[:period].presence || "week"
    @quality = QualityDashboard.new(period_range)
    @row = @quality.operator_rows.find { |row| row[:id] == current_user.id }
    @productivity = Productivity.new(period_range)
    @person = @productivity.person(current_user.id)
    params[:operator_id] = current_user.id.to_s # la liste des refus s'en sert pour son message « rien à reprendre »
    @title, @rows = @quality.detail({ operator_id: current_user.id.to_s })
    @title = "Mes refus de la période et ce que j'ai à reprendre"
    render :my_results
  end

  def readable_procedure?(procedure)
    return true if current_user.admin? || current_user.quality_manager?

    procedure[:post] ? current_user.posts.include?(procedure[:post]) : !procedure[:lead]
  end

  def filtered_actions
    scope = Action.where(created_at: period_range)
    scope = filter_by_type(scope)
    scope = filter_by_category(scope)
    scope = scope.where(user_id: @user_id) if @user_id.present?
    scope
  end

  def period_range
    return parse_custom_range               if @period == "custom"
    return last_week_range                  if @period == "last_week"
    return Time.current.beginning_of_day..Time.current.end_of_day if @period == "today"
    return Time.current.beginning_of_week(:monday)..Time.current.end_of_day if @period == "week"
    return Time.current.beginning_of_month..Time.current.end_of_day if @period == "month"
    return 1.month.ago.beginning_of_month..1.month.ago.end_of_month if @period == "last_month"

    prev = previous_working_day
    prev.beginning_of_day..prev.end_of_day
  end

  def last_week_range
    last_monday = Date.current.beginning_of_week(:monday) - 7.days
    last_monday.beginning_of_day..last_monday.next_day(6).end_of_day
  end

  def previous_working_day
    day = Date.current - 1.day
    day -= 1.day while day.saturday? || day.sunday?
    day
  end

  def parse_custom_range
    @start_date = params[:start_date].presence
    @end_date   = params[:end_date].presence
    start_dt = @start_date ? Date.parse(@start_date).beginning_of_day : 1.month.ago.beginning_of_day
    end_dt   = @end_date   ? Date.parse(@end_date).end_of_day         : Time.current.end_of_day
    start_dt..end_dt
  end

  def filter_by_type(scope)
    return scope.where(actionable_type: "Toy") if @type_filter == "toys"
    return scope.where(actionable_type: "Box") if @type_filter == "boxes"

    scope
  end

  def filter_by_category(scope)
    return scope unless @category_id.present?

    toy_ids = Toy.where(category_id: @category_id).pluck(:id).presence || [0]
    box_ids = Box.where(category_id: @category_id).pluck(:id).presence || [0]
    scope.where(
      "(actionable_type = 'Toy' AND actionable_id IN (:toy_ids)) OR " \
      "(actionable_type = 'Box' AND actionable_id IN (:box_ids))",
      toy_ids: toy_ids, box_ids: box_ids
    )
  end
end
