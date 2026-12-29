require "test_helper"

class PagesControllerTest < ActionDispatch::IntegrationTest
  test "home accessible sans authentification" do
    get root_path
    assert_response :success
  end

  test "healthcheck /up répond 200 sans authentification" do
    get rails_health_check_path
    assert_response :success
  end

  test "les pages légales et l'aide sont publiques" do
    [ mentions_legales_path, confidentialite_path, cgu_path, aide_path ].each do |path|
      get path
      assert_response :success, "#{path} devrait répondre 200 sans authentification"
    end
  end

  test "le footer expose les liens légaux" do
    get root_path
    assert_select "footer nav a", minimum: 5
  end

  test "dashboard réservé à l'admin" do
    sign_in create_user(admin: true)
    get dashboard_path
    assert_response :success
  end

  test "dashboard : volet qualité avec des données, détail au clic et réglage des objectifs" do
    admin = create_user(admin: true)
    operator = create_user(email: "zoe@example.com")
    box = create_box
    touch(box, operator)
    2.times do |i|
      toy = create_toy(box: box, operator: operator, real_price: 5)
      QualityControl.new(toy, checker: admin).decide(outcome: i.zero? ? "market" : "review",
                                                     causes: %w[nettoyage], comment: "Encore sale", nc_slot: 1)
    end
    create_toy(box: box, operator: operator, status: "suppr", discard_causes: %w[dangereux])

    sign_in admin
    %w[today week last_week month last_month prev_day].each do |period|
      get dashboard_path(period: period)
      assert_response :success, "période #{period}"
    end
    assert_equal ["Aujourd'hui", "Hier", "Cette semaine", "Semaine dernière", "Ce mois", "Mois dernier", "Dates libres"],
                 css_select(".period-pill[data-period]").map { |pill| pill.text.strip }
    # avant la mise en service du suivi qualité : TRI « non mesuré », jamais 100 %
    get dashboard_path(period: "custom", start_date: "2026-11-02", end_date: "2026-11-08")
    assert_select ".quality-empty", text: /Non mesuré avant le 07\/12\/2026/
    # 2 jouets contrôlés : sous le seuil, pas de pourcentage ; sur une journée, vue « suivi du jour »
    get dashboard_path(period: "today")
    assert_select ".quality-hero", count: 0
    assert_select ".quality-small-sample", text: /Moins de 20 jouets/
    assert_select "h3", text: /suivi du jour/
    assert_select ".quality-table th", text: "Retraités", count: 0 # aucun retraitement enregistré : colonne masquée
    assert_select ".quality-hint", text: /apparaîtront dès qu'un opérateur/
    QualityCheck.refused.last.update!(reworked_at: Time.current)
    get dashboard_path(period: "today")
    assert_select ".quality-table th", text: "Retraités"
    get dashboard_path(period: "month")
    assert_select ".quality-table th", text: "Délai moyen"
    QualityCheck.refused.last.update!(reworked_at: nil)
    get dashboard_path(period: "today")
    assert_select ".quality-stock-bar .quality-stock-ontime", text: "1" # le refus du jour, dans les délais
    get dashboard_path(period: "month")
    assert_select ".quality-small-sample", text: "1 sur 2"

    QualitySetting.current.update!(min_sample: 1)
    get dashboard_path(period: "today")
    assert_select ".quality-hero", text: "50 %"
    assert_select ".quality-bar-row", text: /Nettoyage/
    assert_select ".quality-table th a", text: "zoe"
    assert_select ".quality-now-tile .quality-now-value", text: "1"

    get dashboard_quality_detail_path(period: "today", cause: "nettoyage")
    assert_response :success
    assert_select "turbo-frame#quality-detail td", text: "Encore sale"
    # clic sur le nom : la non-conformité à reprendre est listée même sur une période sans refus
    get dashboard_quality_detail_path(period: "last_month", operator_id: operator.id)
    assert_select "turbo-frame#quality-detail h3", text: /zoe · refus de la période et non-conformités à reprendre/
    assert_select "turbo-frame#quality-detail tbody tr", count: 1
    # une personne sans refus ni reprise : un message qui dit ce qu'elle a eu de contrôlé, pas une liste vide
    clean = create_user(email: "lea@example.com")
    QualityControl.new(create_toy(box: box, operator: clean, real_price: 4), checker: admin).decide(outcome: "market")
    get dashboard_quality_detail_path(period: "today", operator_id: clean.id)
    assert_select "turbo-frame#quality-detail .quality-empty", text: /Aucun refus reçu.*1 validés sur 1/m
    get dashboard_quality_detail_path(period: "today", scope: "tri", cause: "dangereux")
    assert_select "turbo-frame#quality-detail td", text: "Dangereux"
    get dashboard_quality_detail_path(period: "today", scope: "chart", chart: "valo")
    assert_select "turbo-frame#quality-detail .quality-chart-row", minimum: 1
    get dashboard_quality_detail_path(period: "today", scope: "chart", chart: "tri")
    assert_response :success
    get dashboard_quality_detail_path(period: "today", scope: "chart", chart: "activity", operator_id: User.first.id)
    assert_response :success
    get dashboard_quality_detail_path(period: "today", scope: "chart", chart: "lost_before")
    assert_select "turbo-frame#quality-detail .quality-chart--sub", count: 3
    get dashboard_quality_detail_path(period: "today", scope: "chart", chart: "lost_after")
    assert_select "turbo-frame#quality-detail .quality-chart--sub", count: 3
    get dashboard_quality_detail_path(period: "today", scope: "lost_after")
    assert_response :success
    get dashboard_quality_detail_path(period: "today", scope: "tri", lost: 1)
    assert_response :success
    get dashboard_quality_detail_path(period: "today", scope: "open")
    assert_select "turbo-frame#quality-detail td", text: /Ouverte/
    get dashboard_quality_detail_path(period: "today", week: Date.current.beginning_of_week(:monday).iso8601)
    assert_response :success

    patch quality_setting_path, params: { quality_setting: { target_valo: 85, target_tri: 97, red_after_days: 2, min_sample: 15 } }
    assert_equal [85, 97, 2, 15], QualitySetting.current.then { |s| [s.target_valo, s.target_tri, s.red_after_days, s.min_sample] }
    patch quality_setting_path, params: { quality_setting: { target_valo: 150 } }
    assert_equal 85, QualitySetting.current.target_valo

    # Productivité : la carte, le graphique d'une personne, les réglages (cible, horaires, temps de gamme).
    get dashboard_path(period: "today")
    assert_select ".quality-saturation"
    assert_select "input[name='quality_setting[am_start_time]'][value='08:30']"
    get dashboard_quality_detail_path(period: "today", scope: "saturation", operator_id: User.first.id)
    assert_select "turbo-frame#quality-detail .quality-satchart"
    category = Category.for_toys.first
    patch quality_setting_path, params: { quality_setting: { target_saturation: 75, break_minutes: 20, am_start_time: "09:00", discard_minutes: "2.5" },
                                          gammes: { category.id => "12,5" } }
    setting = QualitySetting.current
    assert_equal [75, 20, 540, 2.5, 12.5],
                 [setting.target_saturation, setting.break_minutes, setting.am_start, setting.discard_minutes.to_f, category.reload.gamme_minutes.to_f]
    patch quality_setting_path, params: { quality_setting: { am_start_time: "14:00" }, gammes: { category.id => "30" } }
    assert_equal [540, 12.5], [QualitySetting.current.am_start, category.reload.gamme_minutes.to_f] # horaires dans le désordre : rien n'est enregistré
  end

  test "volet qualité : un employé n'a que le détail de ses propres chiffres, et pas les réglages" do
    sign_in create_user
    get dashboard_quality_detail_path
    assert_response :success
    patch quality_setting_path, params: { quality_setting: { target_valo: 10 } }
    assert_equal 90, QualitySetting.current.target_valo
  end

  test "procédures : chacun lit celles des postes cochés dans sa matrice, chargé qualité et admin lisent tout" do
    get procedures_path
    assert_redirected_to new_user_session_path

    sign_in create_user # TRI et VALO cochés
    get procedures_path
    assert_select "a.procedure-card", count: 3
    get procedure_path("operateur") # ancien nom de la procédure Valorisation
    assert_redirected_to procedure_path("valorisation")
    get procedure_path("valorisation")
    assert_response :success
    assert_select ".procedure-causes li", count: QualityCause::DISCARD.size
    get procedure_path("tri")
    assert_response :success
    assert_select ".procedure-causes li", count: QualityCause::TRI_KEYS.size + QualityCause::TRI_CHECKS.size
    get procedure_path("connexion")
    assert_response :success
    assert_select "h2", text: /matrice de compétences/, count: 0 # partie réservée au chargé qualité et à l'admin
    %w[controle-qualite prix tableau-de-bord].each do |slug|
      get procedure_path(slug)
      assert_redirected_to root_path
    end
    sign_out :user

    # Le poste coché suffit, quel que soit le poste du moment ; sans case cochée, seulement la connexion.
    pricer = create_user
    grant_posts(pricer, "prix")
    sign_in pricer, post: "prix"
    get procedures_path
    assert_select "a.procedure-card", count: 2
    get procedure_path("prix")
    assert_response :success
    get procedure_path("controle-qualite")
    assert_redirected_to root_path
    sign_out :user

    manager = create_user(post: "charge_qualite")
    manager.update!(quality_manager: true)
    [manager, create_user(admin: true, post: "valo")].each do |lead|
      sign_in lead, post: lead.current_post
      get procedures_path
      assert_select "a.procedure-card", count: 6
      %w[connexion tri valorisation controle-qualite prix tableau-de-bord].each do |slug|
        get procedure_path(slug)
        assert_response :success, slug
        assert_select "button", text: "Imprimer en PDF"
      end
      sign_out :user
    end
    sign_in create_user(admin: true)
    get procedure_path("connexion")
    assert_select "h2", text: /matrice de compétences/
    get procedure_path("tableau-de-bord")
    assert_select ".procedure-table td", text: "#{QualitySetting.current.target_valo} %"
    get procedure_path("inconnue")
    assert_response :not_found
  end

  test "tableau de bord d'un employé : ses résultats, pas le tableau complet" do
    sign_in create_user
    get dashboard_path
    assert_response :success
    assert_select "h1", /Mes résultats/
    assert_select ".quality-saturation", count: 0
  end

  test "projet réservé à l'admin (et crée les leviers A-D à la volée)" do
    sign_in create_user(admin: true)
    get projet_path
    assert_response :success
    assert_equal 17, ProjetLevier.count
    assert_equal 2, ProjetLevier.where(module_code: "D").count
  end

  test "devis figé « Projet Industrie 31950 » : couverture 355h / 31 950 € / 2027, sans rien créer en base" do
    sign_in create_user(admin: true)
    get projet_devis_path("industrie-31950")
    assert_response :success
    assert_equal 0, ProjetLevier.count
    assert_equal ["355h", "31 950 €", "2027"], css_select(".cover-meta-item .val").map { |e| e.text.strip }.to_a
    assert_equal ["88h", "193h", "74h"], css_select(".module-header .h").map { |e| e.text.strip }.to_a
    assert_select ".levier:not(.levier--off)", 10
    assert_equal ["T1 2027", "T2 – T3 2027", "T4 2027", "2027"], css_select(".recap-global td:nth-child(2)").map { |e| e.text.strip }.to_a
    assert_select ".devis-page", 7
    assert_no_match(/2026 — 2027|S2 2026|TOTAL MODULE D|2026-RPV2-01|Juin 2026/, response.body)
    assert_select ".devis-header .header-right", text: /Devis N° 2026-RPV2-02\s+Client : Enjoué\s+Date : 25\/11\/2026/
  end

  test "devis figé inconnu : 404 ; refusé à un employé" do
    sign_in create_user(admin: true)
    get projet_devis_path("inconnu")
    assert_response :not_found
    sign_out :user
    sign_in create_user
    get projet_devis_path("industrie-31950")
    assert_redirected_to root_path
  end

  test "projet refusé à un employé (redirection, pas de 500)" do
    sign_in create_user
    get projet_path
    assert_redirected_to root_path
    assert flash[:alert].present?
  end

  test "mes résultats : hors chargé qualité et admin, chacun ne voit que ses propres performances" do
    admin = create_user(admin: true)
    zoe = create_user(email: "zoe.martin@example.com")
    leo = create_user(email: "leo.petit@example.com")
    box = create_box
    [zoe, leo].each do |operator|
      toy = create_toy(box: box, operator: operator)
      touch(toy, operator)
      QualityControl.new(toy, checker: admin).decide(outcome: "review", causes: %w[nettoyage],
                                                     comment: "Sale chez #{operator.full_name}", nc_slot: 1)
    end

    sign_in zoe
    get dashboard_path(period: "today")
    assert_response :success
    assert_select "h1", /Mes résultats/
    assert_select ".my-results-tile", 4
    assert_match "Sale chez Zoe Martin", response.body
    assert_no_match(/Leo Petit|leo\.petit/, response.body)
    assert_select ".quality-settings", count: 0 # ni réglages ni tableau complet

    # la fenêtre de détail ne montre jamais une autre personne
    get dashboard_quality_detail_path(period: "today", operator_id: leo.id)
    assert_match "Sale chez Zoe Martin", response.body
    assert_no_match(/Sale chez Leo Petit/, response.body)
    get dashboard_export_csv_path
    assert_response :redirect
    patch quality_setting_path, params: { quality_setting: { target_valo: 10 } }
    assert_not_equal 10, QualitySetting.current.target_valo
  end

  test "tableau de bord complet : chargé qualité oui, mais réglages et export réservés à l'admin" do
    manager = create_user(post: "charge_qualite")
    manager.update!(quality_manager: true)
    sign_in manager
    get dashboard_path
    assert_response :success
    assert_select "h1", /Tableau de bord/
    get dashboard_export_csv_path
    assert_response :redirect
    patch quality_setting_path, params: { quality_setting: { target_valo: 10 } }
    assert_not_equal 10, QualitySetting.current.target_valo

    sign_in create_user(admin: true, post: "valo") # un admin qui aide à la VALO
    get dashboard_path
    assert_select "h1", /Mes résultats/
  end
end
