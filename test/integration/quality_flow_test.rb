require "test_helper"

# Parcours qualité : CQ refusé → retraitement → 2e tour → arbitrage.
class QualityFlowTest < ActionDispatch::IntegrationTest
  setup do
    @admin = create_user(admin: true)
    @operator = create_user
    @toy = create_toy(operator: @operator, operator_note: "Nettoyé au chiffon")
    touch(@toy, @operator)
    grant_posts(@operator, "valo")
  end

  # L'emplacement NC part toujours du formulaire (la liste est dans la fenêtre) ;
  # il ne sert qu'au refus du 1er tour.
  def decide(toy, status, causes: [], comment: nil, real_price: "12", nc_slot: 3)
    patch confirm_verify_toy_path(toy),
          params: { status: status, quality: { causes: causes, comment: comment, nc_slot: nc_slot }, toy: { real_price: real_price } }
  end

  # Poste PRIX : fixe le vrai prix d'un jouet accepté (ou le refuse, avec `status: "review"`).
  def set_price(toy, real_price = "12", **refusal)
    patch confirm_price_toy_path(toy), params: { toy: { real_price: real_price } }.merge(refusal)
  end

  test "refus du 1er tour : emplacement NC obligatoire, affiché à l'opérateur, libéré au retraitement" do
    sign_in @admin
    get verify_toy_path(@toy)
    assert_select "#cqDecisionModal select[name='quality[nc_slot]'] option", count: 15 # invite + NC 1 à NC 14
    decide(@toy, "review", causes: %w[nettoyage], comment: "Sale", nc_slot: "")
    assert_response :unprocessable_entity
    assert_select ".verify-errors", text: /Emplacement à choisir/
    decide(@toy, "review", causes: %w[nettoyage], comment: "Sale", nc_slot: 15) # hors étagère
    assert_response :unprocessable_entity
    assert @toy.reload.pending?

    decide(@toy, "review", causes: %w[nettoyage], comment: "Sale", nc_slot: 5)
    assert_equal "Jouet renvoyé en revalorisation : je le pose en NC 5.", flash[:notice]
    assert_equal 5, @toy.reload.quality_checks.sole.nc_slot
    assert_equal({ 5 => 1 }, QualityCheck.nc_occupancy)
    assert_match(/posé en NC 5/, @toy.actions.order(:id).last.content)
    get toys_path(filter: "review")
    assert_select ".toy-card-review-badge .toy-card-nc-slot", text: "NC 5"
    # le contrôleur suivant voit que l'emplacement est déjà pris (sans être bloqué)
    other = create_toy(operator: @operator)
    get verify_toy_path(other)
    assert_select "select[name='quality[nc_slot]'] option[value='5']", text: "NC 5 · déjà 1 jouet"
    sign_out @admin

    sign_in @operator
    get edit_toy_path(@toy)
    assert_select ".quality-round--past .quality-round-title", text: /posé en NC 5/
    patch toy_path(@toy), params: { toy: { operator_note: "Nettoyé", clean: "1", photo: photo_upload } }
    assert @toy.reload.pending?
    assert_empty QualityCheck.nc_occupancy
    sign_out @operator

    # 2e refus : le jouet à arbitrer est posé sur l'étagère lui aussi ; au rebut, rien à choisir
    sign_in @admin
    decide(@toy, "review", causes: %w[nettoyage], comment: "Toujours sale", nc_slot: "")
    assert_response :unprocessable_entity
    decide(@toy, "review", causes: %w[nettoyage], comment: "Toujours sale", nc_slot: 9)
    assert @toy.reload.arbitrage?
    assert_equal "2e refus, jouet à arbitrer : je le pose en NC 9.", flash[:notice]
    assert_equal({ 9 => 1 }, QualityCheck.nc_occupancy)
    get toys_path(filter: "arbitrage")
    assert_select ".toy-card-review-badge .toy-card-nc-slot", text: "NC 9"
    get verify_toy_path(@toy)
    assert_select "select[name='quality[nc_slot]']", count: 0
    decide(other, "suppr", causes: %w[nettoyage], comment: "Irrécupérable", nc_slot: "")
    assert other.reload.suppr?
  end

  test "nombre d'emplacements NC réglable au tableau de bord" do
    sign_in @admin
    patch quality_setting_path, params: { quality_setting: { nc_slots: 6 } }
    assert_equal 6, QualitySetting.current.nc_slots
    get verify_toy_path(@toy)
    assert_select "select[name='quality[nc_slot]'] option", count: 7
    decide(@toy, "review", causes: %w[nettoyage], comment: "Sale", nc_slot: 7)
    assert_response :unprocessable_entity
    patch quality_setting_path, params: { quality_setting: { nc_slots: 0 } }
    assert_equal 6, QualitySetting.current.nc_slots
  end

  test "1er tour : accepté sans commentaire = bon du 1er coup, le jouet attend son prix" do
    sign_in @admin
    get verify_toy_path(@toy)
    assert_select "input[name='toy[real_price]']", count: 0 # le contrôle ne fixe plus le prix
    decide(@toy, "market")
    assert_redirected_to toys_path
    assert @toy.reload.pricing?
    assert_nil @toy.real_price, "un prix envoyé au contrôle est ignoré"
    check = @toy.quality_checks.sole
    assert_equal [1, "accepted", "Nettoyé au chiffon"], [check.round, check.decision, check.operator_comment]
    assert_equal @operator, check.operator
    assert_equal @admin, check.checker
  end

  test "mise en vente refusée sans le vrai prix du jouet ; le prix de l'IA n'est pas modifié" do
    @toy.update_columns(price: 8)
    sign_in @admin
    decide(@toy, "market")
    get price_toy_path(@toy)
    assert_select "form[action='#{confirm_price_toy_path(@toy)}'] input[name='toy[real_price]']"
    assert_select ".verify-btn-suppr", count: 0 # le poste PRIX ne jette pas
    set_price(@toy, "")
    assert_response :unprocessable_entity
    assert_select ".alert", text: /vrai prix du jouet est obligatoire/
    set_price(@toy, "beaucoup")
    assert_response :unprocessable_entity
    assert_select "input[name='toy[real_price]'][value=beaucoup]" # la saisie est conservée
    assert @toy.reload.pricing?
    assert_equal 1, @toy.quality_checks.count

    patch confirm_price_toy_path(@toy), params: { toy: { real_price: "12,50 €", price: "99" } }
    assert_redirected_to toys_path(filter: "pricing")
    assert @toy.reload.market?
    assert_equal [12.5, 8], [@toy.real_price, @toy.price]
    assert_equal @admin, @toy.priced_by
    assert_match(/\[PRIX\] .* a fixé le prix du jouet J#{@toy.id} : 12,50 €/, @toy.actions.order(:id).last.content)
    get toy_path(@toy)
    assert_select ".toy-card-price-badge", text: "12,50 €"
    get price_toy_path(@toy)
    assert_select "input[name='toy[real_price]'][value='12,50 €']"
    assert_select ".verify-input--frozen", text: "8 €"
    assert_select "input[name='toy[price]'], input[name='toy[location]'], input[name='toy[barcode]']", count: 0
  end

  test "écran de contrôle : critères figés, problèmes détectés dans la fenêtre, ni vrac ni don" do
    sign_in @admin
    get verify_toy_path(@toy)
    assert_select ".verify-conditions--frozen .condition-toggle-label", count: 6
    assert_select ".verify-conditions input", count: 0
    assert_select ".quality-round-title", text: /1er tour/
    # les causes ne sont proposées que dans la fenêtre ouverte par Revaloriser ou Jeter
    assert_select "input[name='quality[causes][]']", count: QualityCause::CQ_OFFERED.size
    assert_select "#cqDecisionModal input[name='quality[causes][]']", count: QualityCause::CQ_OFFERED.size
    assert_select "#cq_cause_prix, #cq_cause_categorie", count: 0
    assert_select "label[for=cq_cause_photo]", text: /Impression photo/
    assert_select "button[data-bs-target='#cqDecisionModal']", count: 2
    assert_select "#cqDecisionModal button[name=status]", count: 2
    assert_select "button[name=status][value=vrac], button[name=status][value=don]", count: 0
    decide(@toy, "vrac", comment: "Servira de pièces")
    assert_response :unprocessable_entity
    decide(@toy, "don", comment: "Trop usé")
    assert_response :unprocessable_entity
    assert @toy.reload.pending?
  end

  test "un refus exige au moins une cause et un commentaire" do
    sign_in @admin
    decide(@toy, "review", causes: [], comment: "sale")
    assert_response :unprocessable_entity
    decide(@toy, "review", causes: %w[nettoyage], comment: " ")
    assert_response :unprocessable_entity
    assert_select "#cq_cause_nettoyage[checked]" # la saisie est conservée
    decide(@toy, "review", causes: %w[inconnue], comment: "sale")
    assert_response :unprocessable_entity
    assert @toy.reload.pending?
    assert_equal "Nettoyé au chiffon", @toy.operator_note
    assert_empty @toy.quality_checks
  end

  test "parcours complet : refus, retraitement, 2e refus, arbitrage vers le rebut" do
    sign_in @admin
    decide(@toy, "review", causes: %w[nettoyage completude], comment: "Encore sale, il manque un dé")
    assert @toy.reload.review?
    assert_nil @toy.operator_note, "la note du 2e tour doit être libre"
    first = @toy.quality_checks.sole
    assert_equal %w[nettoyage completude], first.causes
    assert_equal 1, QualityCheck.awaiting_rework.count
    sign_out @admin

    # l'opérateur arrive sur ses CQ refusés dès la connexion
    post user_session_path, params: { user: { email: @operator.email, password: "motdepasse" } }
    assert_redirected_to toys_path(filter: "review")
    follow_redirect!
    assert_select ".toy-card-review-badge", text: /CQ refusé/
    get edit_toy_path(@toy)
    assert_select ".quality-round--past", text: /Encore sale, il manque un dé/
    assert_select ".quality-round--past", text: /Nettoyé au chiffon/
    assert_select "textarea[name='toy[operator_note]']", text: ""

    patch toy_path(@toy), params: { toy: { operator_note: "Nettoyé à nouveau, dé ajouté", clean: "1", photo: photo_upload } }
    assert_redirected_to toys_path(filter: "review")
    assert @toy.reload.pending?
    assert_not_nil first.reload.reworked_at
    assert_equal 0, QualityCheck.awaiting_rework.count
    sign_out @operator

    sign_in @admin
    get verify_toy_path(@toy)
    assert_select ".quality-round-title", text: /2e tour/
    # 2e tour : commentaire obligatoire même pour valider
    decide(@toy, "market")
    assert_response :unprocessable_entity
    # deux oublis = deux messages séparés, en français
    decide(@toy, "review", causes: [], comment: "", nc_slot: "")
    assert_select ".verify-errors > div", minimum: 2
    assert_select ".verify-errors", text: /\band\b/, count: 0
    assert_equal "a et b", %w[a b].to_sentence
    decide(@toy, "review", causes: %w[completude], comment: "Il manque toujours le dé")
    assert @toy.reload.arbitrage?
    assert_equal [1, 2], @toy.quality_checks.order(:id).pluck(:round)

    # à arbitrer : plus de renvoi possible, l'admin choisit la destination
    get toys_path(filter: "arbitrage")
    assert_select ".toy-card-review-badge", text: /À arbitrer/
    get verify_toy_path(@toy)
    assert_select "button[name=status][value=review]", count: 0
    decide(@toy, "review", causes: %w[completude], comment: "encore")
    assert_response :unprocessable_entity
    assert_select "#cqDecisionModal button[name=status][value=suppr]"
    decide(@toy, "suppr", causes: %w[completude])
    assert_response :unprocessable_entity
    decide(@toy, "suppr", causes: %w[completude], comment: "Le dé est introuvable")
    assert_redirected_to toys_path(filter: "arbitrage")
    assert @toy.reload.suppr?
    assert_equal [1, 2, 3], @toy.quality_checks.order(:id).pluck(:round)
    assert_empty @toy.quality_checks.unresolved
  end

  test "un refus ne touche pas aux critères saisis par l'opérateur" do
    @toy.update_columns(clean: true, complete: true, playable: true)
    sign_in @admin
    patch confirm_verify_toy_path(@toy),
          params: { status: "review", quality: { causes: %w[nettoyage photo], comment: "Sale, photo floue", nc_slot: 2 },
                    toy: { clean: "0", complete: "0", playable: "0" } }
    @toy.reload
    assert @toy.review?
    assert @toy.clean?, "le critère garde ce que l'opérateur a saisi : c'est la cause « Nettoyage » qui dit ce que le contrôle a vu"
    assert @toy.complete?
    assert @toy.playable?
    get toy_path(@toy)
    assert_select ".toy-show-condition-item.ok", text: /Propre/
    assert_select ".quality-round--past .quality-cause-pill", text: /Nettoyage/
    assert_select ".quality-round--past .quality-cause-pill", text: /Impression photo/
  end

  test "une ancienne cause retirée (Prix, Catégorie) reste lisible dans l'historique" do
    QualityCheck.create!(toy: @toy, round: 1, decision: "refused", causes: %w[prix categorie], cq_comment: "Trop cher",
                         operator: @operator, checker: @admin)
    sign_in @admin
    get toy_path(@toy)
    assert_select ".quality-cause-pill", text: /Prix/
    assert_select ".quality-cause-pill", text: /Catégorie/
  end

  test "2e tour validé avec commentaire" do
    sign_in @admin
    decide(@toy, "review", causes: %w[photo], comment: "Photo floue")
    sign_out @admin
    sign_in @operator
    patch toy_path(@toy), params: { toy: { clean: "1", photo: photo_upload } }
    sign_out @operator
    sign_in @admin
    decide(@toy, "market", comment: "Revalorisation réussie")
    assert @toy.reload.pricing?
    assert_equal %w[refused accepted], @toy.quality_checks.order(:id).pluck(:decision)
    assert_empty @toy.quality_checks.unresolved
  end

  test "rebut dès le 1er tour : au moins un problème et un commentaire" do
    sign_in @admin
    decide(@toy, "suppr", comment: "Dangereux")
    assert_response :unprocessable_entity
    assert_select ".alert", text: /au moins un problème/
    decide(@toy, "suppr", causes: %w[securite])
    assert_response :unprocessable_entity
    assert @toy.reload.pending?
    decide(@toy, "suppr", causes: %w[securite], comment: "Dangereux", real_price: "")
    assert @toy.reload.suppr?
    check = @toy.quality_checks.sole
    assert_equal ["discarded", %w[securite]], [check.decision, check.causes]
  end

  test "corriger un jouet déjà en vente ne crée pas de nouveau contrôle" do
    sign_in @admin
    decide(@toy, "market")
    set_price(@toy, "12")
    assert @toy.reload.market?
    decide(@toy, "market") # un admin rouvre le contrôle d'un jouet en vente et l'enregistre
    set_price(@toy, "15")  # le prix se corrige au poste PRIX
    assert_equal 15, @toy.reload.real_price
    assert @toy.market?
    assert_equal 1, @toy.quality_checks.count
  end

  test "bandeau orange puis rouge selon les jours ouvrés" do
    sign_in @admin
    decide(@toy, "review", causes: %w[nettoyage], comment: "Sale")
    check = @toy.quality_checks.sole
    monday = Time.find_zone("Europe/Paris").parse("2026-11-16 10:00")
    check.update_columns(created_at: monday)

    travel_to monday + 3.days do # jeudi : 3 jours ouvrés, encore orange
      assert_not check.late?
      reset! # la session Devise expire quand on voyage dans le temps
      sign_in @admin
      get toys_path(filter: "review")
      assert_select ".toy-card-review-badge--late", count: 0
      assert_select ".toy-card-review-badge", text: /3 j/
    end
    travel_to monday + 4.days do # vendredi : 4e jour, rouge
      assert check.late?
      reset!
      sign_in @admin
      get toys_path(filter: "review")
      assert_select ".toy-card-review-badge--late", text: /en retard/
      assert_select ".filter-tab-rework--late"
    end
    QualitySetting.current.update!(red_after_days: 5)
    travel_to(monday + 4.days) { assert_not check.reload.late? }
  end

  test "réattribution : l'admin confie un CQ refusé à un autre opérateur" do
    other = grant_posts(create_user, "valo")
    sign_in @admin
    decide(@toy, "review", causes: %w[nettoyage], comment: "Sale")
    patch reassign_toy_path(@toy), params: { user_id: other.id }
    assert_equal other, @toy.reload.assignee
    assert_equal @operator, @toy.operator, "la non-conformité reste au valorisateur d'origine"
    sign_out @admin

    post user_session_path, params: { user: { email: other.email, password: "motdepasse" } }
    assert_redirected_to toys_path(filter: "review")
    follow_redirect!
    assert_select "a.toy-card[href*='/toys/#{@toy.id}']"
    get edit_toy_path(@toy)
    assert_response :success
    patch toy_path(@toy), params: { toy: { clean: "1", photo: photo_upload } }
    assert @toy.reload.pending?
    sign_out other

    # le valorisateur d'origine ne l'a plus dans sa liste « à reprendre »
    post user_session_path, params: { user: { email: @operator.email, password: "motdepasse" } }
    assert_redirected_to root_path
  end

  test "le bloc Confier n'apparaît pas pendant qu'un admin crée son propre jouet" do
    sign_in @admin
    get new_box_toy_path(create_box)
    follow_redirect!
    assert_select ".reassign-box", count: 0

    # mais il apparaît sur le brouillon laissé par un opérateur absent, et sur un jouet enregistré
    draft = create_toy(operator: @operator, status: "draft")
    get edit_toy_path(draft, new: true)
    assert_select ".reassign-box button", text: /Confier/
    get toy_path(@toy)
    assert_select ".reassign-box button", text: /Confier/
  end

  test "réattribution refusée à un opérateur" do
    sign_in @operator
    patch reassign_toy_path(@toy), params: { user_id: create_user.id }
    assert_nil @toy.reload.assignee
  end

  test "jet à l'entrée : au moins une cause, enregistrée sur le jouet" do
    sign_in @operator
    box = create_box
    assert_no_difference("Toy.count") { post quick_discard_box_toys_path(box), params: { toy: { operator_note: "x" } } }
    assert_redirected_to box_path(box)
    assert_difference("Toy.count", 1) do
      post quick_discard_box_toys_path(box), params: { toy: { discard_causes: %w[sans_ce incomplet pirate] } }
    end
    toy = Toy.last
    assert_equal %w[sans_ce incomplet], toy.discard_causes
    assert_equal @operator, toy.operator
    assert toy.suppr?, "sans destination choisie : rebut"

    # l'opérateur peut aussi choisir le don ou le vrac
    post quick_discard_box_toys_path(box), params: { toy: { discard_causes: %w[hors_perimetre], destination: "don" } }
    assert Toy.last.don?
    post quick_discard_box_toys_path(box), params: { toy: { discard_causes: %w[incomplet], destination: "vrac" } }
    assert Toy.last.vrac?
    post quick_discard_box_toys_path(box), params: { toy: { discard_causes: %w[incomplet], destination: "market" } }
    assert Toy.last.suppr?, "destination inconnue : rebut"

    get box_path(box)
    assert_select "#quickDiscardModal input[name='toy[destination]']", count: 3
    assert_select "#quickDiscardModal .cause-chips:not(.discard-destinations) .cause-chip", count: QualityCause::DISCARD.size
    assert_select "#quickDiscardModal .cause-legend li", count: QualityCause::DISCARD.size
  end

  test "un nouveau jouet est rattaché à son valorisateur" do
    sign_in @operator
    get new_box_toy_path(create_box)
    assert_equal @operator, Toy.last.operator
  end

  # ── Le contrôleur s'est trompé : corriger ou annuler un refus ──────────────

  test "corriger un refus : causes, commentaire et emplacement, tant que le jouet n'est pas retraité" do
    sign_in @admin
    decide(@toy, "review", causes: %w[nettoyage], comment: "Sale", nc_slot: 5)
    check = @toy.reload.quality_checks.sole
    get toy_path(@toy)
    assert_select "a[href='#{edit_refusal_toy_path(@toy)}']", text: /Corriger ou annuler ce refus/
    get edit_refusal_toy_path(@toy)
    assert_select "input[name='quality[causes][]']", count: QualityCause::CQ_OFFERED.size
    assert_select "input[name='quality[causes][]'][checked]", count: 1
    assert_select "select[name='quality[nc_slot]'] option[selected]", text: "NC 5" # le jouet ne se compte pas lui-même
    assert_select "textarea[name='quality[comment]']", text: /Sale/

    # mêmes règles qu'au refus
    patch update_refusal_toy_path(@toy), params: { quality: { causes: [], comment: "", nc_slot: "" } }
    assert_response :unprocessable_entity
    assert_select ".verify-errors > div", count: 3
    assert_equal ["Sale", 5, %w[nettoyage]], check.reload.values_at(:cq_comment, :nc_slot, :causes)

    patch update_refusal_toy_path(@toy), params: { quality: { causes: %w[completude securite], comment: "Il manque un dé", nc_slot: 7 } }
    assert_redirected_to toy_path(@toy)
    assert_equal "Refus du jouet J#{@toy.id} corrigé : je le pose en NC 7.", flash[:notice]
    assert_equal ["Il manque un dé", 7, %w[completude securite]], check.reload.values_at(:cq_comment, :nc_slot, :causes)
    assert @toy.reload.review?
    assert_equal({ 7 => 1 }, QualityCheck.nc_occupancy)
    assert_match(/a corrigé le refus du jouet J#{@toy.id} \(tour 1\) : .*Il manque un dé — posé en NC 7/, @toy.actions.order(:id).last.content)
    sign_out @admin

    # l'opérateur ne voit pas le bouton et n'y a pas accès
    sign_in @operator
    get edit_toy_path(@toy)
    assert_select "a[href='#{edit_refusal_toy_path(@toy)}']", count: 0
    patch update_refusal_toy_path(@toy), params: { quality: { causes: %w[nettoyage], comment: "x", nc_slot: 1 } }
    assert_equal "Il manque un dé", check.reload.cq_comment
    delete cancel_refusal_toy_path(@toy), params: { quality: { cancel_comment: "x" } }
    assert @toy.reload.review?

    # une fois retraité, le refus est figé
    patch toy_path(@toy), params: { toy: { operator_note: "Dé ajouté", photo: photo_upload } }
    assert @toy.reload.pending?
    sign_out @operator
    sign_in @admin
    get toy_path(@toy)
    assert_select "a[href='#{edit_refusal_toy_path(@toy)}']", count: 0
    get edit_refusal_toy_path(@toy)
    assert_redirected_to toy_path(@toy)
    patch update_refusal_toy_path(@toy), params: { quality: { causes: %w[nettoyage], comment: "x", nc_slot: 1 } }
    delete cancel_refusal_toy_path(@toy), params: { quality: { cancel_comment: "x" } }
    assert_equal "Il manque un dé", check.reload.cq_comment
  end

  test "annuler un refus du 1er tour : le jouet attend de nouveau le contrôle, sans non-conformité" do
    sign_in @admin
    decide(@toy, "review", causes: %w[nettoyage], comment: "Sale", nc_slot: 5)
    assert_nil @toy.reload.operator_note

    # la fenêtre de confirmation demande pourquoi : sans commentaire, rien ne change
    get edit_refusal_toy_path(@toy)
    assert_select "#cancelRefusalModal form[action='#{cancel_refusal_toy_path(@toy)}'] textarea[name='quality[cancel_comment]']"
    assert_select "#cancelRefusalModal button[disabled]", text: /Confirmer : annuler le refus/
    delete cancel_refusal_toy_path(@toy), params: { quality: { cancel_comment: "  " } }
    assert_response :unprocessable_entity
    assert_select ".verify-errors", text: /écrivez pourquoi/
    assert @toy.reload.review?
    assert_equal 1, @toy.quality_checks.count

    delete cancel_refusal_toy_path(@toy), params: { quality: { cancel_comment: "Erreur de jouet" } }
    assert_redirected_to verify_toy_path(@toy)
    @toy.reload
    assert @toy.pending?
    assert_equal "Nettoyé au chiffon\n#{@admin.full_name} : Erreur de jouet", @toy.operator_note,
                 "la note de l'opérateur revient, suivie du commentaire signé du contrôleur"
    assert_empty @toy.quality_checks
    assert_empty QualityCheck.nc_occupancy
    assert_match(/a annulé le refus du jouet J#{@toy.id} \(tour 1\) : .*Sale — posé en NC 5 — annulé : Erreur de jouet/,
                 @toy.actions.order(:id).last.content)
    # le contrôle reprend au 1er tour : mise en vente sans commentaire = bon du 1er coup
    follow_redirect!
    assert_select ".quality-round-title", text: /1er tour/
    decide(@toy, "market")
    assert @toy.reload.pricing?
    assert_equal [[1, "accepted"]], @toy.quality_checks.pluck(:round, :decision)
  end

  test "jouet déjà validé puis refusé : c'est un 1er refus, l'opérateur le reprend ; l'arbitrage attend un 2e refus" do
    sign_in @admin
    decide(@toy, "market")
    set_price(@toy)
    assert @toy.reload.market?
    decide(@toy, "review", causes: %w[nettoyage], comment: "Sale, vu en rayon", nc_slot: 4)
    assert @toy.reload.review?, "un jouet validé puis refusé part chez l'opérateur, pas à l'arbitrage"
    assert_equal [[1, "accepted"], [1, "refused"]], @toy.quality_checks.order(:id).pluck(:round, :decision)
    sign_out @admin

    sign_in @operator
    get toys_path(filter: "review")
    assert_select ".toy-card-review-badge .toy-card-nc-slot", text: "NC 4"
    patch toy_path(@toy), params: { toy: { operator_note: "Nettoyé", photo: photo_upload } }
    assert @toy.reload.pending?
    sign_out @operator

    sign_in @admin
    get verify_toy_path(@toy)
    assert_select ".quality-round-title", text: /2e tour/
    decide(@toy, "review", causes: %w[nettoyage], comment: "Toujours sale", nc_slot: 9)
    assert @toy.reload.arbitrage?
  end

  test "les NC avant tout : pas de nouveau jouet tant qu'un refus d'un jour précédent attend d'être repris" do
    box = create_box
    sign_in @admin
    decide(@toy, "review", causes: %w[completude], comment: "Il manque la règle", nc_slot: 6)
    sign_out @admin

    # Refus du jour : le travail en cours n'est pas coupé.
    sign_in @operator
    assert_difference -> { Toy.count }, 1 do
      get new_box_toy_path(box)
    end
    assert_redirected_to(/edit/)

    # Le lendemain : plus de nouveau jouet ni de « jeter directement », on est renvoyé sur « À reprendre ».
    @toy.quality_checks.sole.update_columns(created_at: 1.day.ago)
    assert_no_difference -> { Toy.count } do
      get new_box_toy_path(box)
      assert_redirected_to toys_path(filter: "review")
      post quick_discard_box_toys_path(box), params: { toy: { discard_causes: %w[sale] } }
      assert_redirected_to toys_path(filter: "review")
    end
    assert_match(/votre jouet refusé/, flash[:alert])
    follow_redirect!
    assert_select ".rework-first-note", text: /Pas de nouveau jouet/

    # Seule issue pour l'opérateur : reprendre le jouet. Le blocage tombe aussitôt.
    patch toy_path(@toy), params: { toy: { operator_note: "Règle retrouvée", photo: photo_upload } }
    assert @toy.reload.pending?
    assert_difference -> { Toy.count }, 1 do
      get new_box_toy_path(box)
    end
    sign_out @operator
  end

  test "les NC avant tout : un jouet confié à quelqu'un d'autre libère l'un et bloque l'autre" do
    box = create_box
    other = create_user
    sign_in @admin
    decide(@toy, "review", causes: %w[completude], comment: "Il manque la règle", nc_slot: 6)
    @toy.quality_checks.sole.update_columns(created_at: 1.day.ago)
    patch reassign_toy_path(@toy), params: { user_id: other.id }
    sign_out @admin

    sign_in @operator
    assert_difference -> { Toy.count }, 1 do
      get new_box_toy_path(box)
    end
    sign_out @operator
    sign_in other
    assert_no_difference -> { Toy.count } do
      get new_box_toy_path(box)
    end
    assert_redirected_to toys_path(filter: "review")
  end

  test "annuler un 2e refus : le jouet revient au 2e tour et le 1er refus est rouvert" do
    sign_in @admin
    decide(@toy, "review", causes: %w[nettoyage], comment: "Sale")
    first = @toy.reload.quality_checks.sole
    sign_out @admin
    sign_in @operator
    patch toy_path(@toy), params: { toy: { operator_note: "Nettoyé", photo: photo_upload } }
    sign_out @operator
    sign_in @admin
    decide(@toy, "review", causes: %w[nettoyage], comment: "Toujours sale", nc_slot: 9)
    assert @toy.reload.arbitrage?
    assert_not_nil first.reload.resolved_at

    get edit_refusal_toy_path(@toy)
    assert_select ".quality-round-title", text: /2e tour/
    delete cancel_refusal_toy_path(@toy), params: { quality: { cancel_comment: "Il était propre" } }
    @toy.reload
    assert @toy.pending?
    assert_equal "Nettoyé\n#{@admin.full_name} : Il était propre", @toy.operator_note
    assert_equal [first], @toy.quality_checks.to_a
    assert_nil first.reload.resolved_at
    assert_not_nil first.reworked_at
    get verify_toy_path(@toy)
    assert_select ".quality-round-title", text: /2e tour/
  end

  # ── Étape PRIX séparée du contrôle qualité ──────────────────────────────

  test "postes séparés : le contrôleur accepte, le poste PRIX fixe le prix, chacun dans ses catégories" do
    controller = grant_posts(create_user(post: "cq"), "cq")
    pricer = grant_posts(create_user(post: "prix"), "prix")
    closed = create_toy(category: Category.create!(name: "Puzzle"), operator: @operator) # catégorie non cochée

    sign_in controller
    get toys_path
    assert_select "a.toy-card[href*='/toys/#{@toy.id}']"
    assert_select "a.toy-card[href*='/toys/#{closed.id}']", count: 0
    get verify_toy_path(closed)
    assert_response :redirect, "catégorie non cochée : pas de contrôle"
    get price_toy_path(@toy)
    assert_response :redirect, "le contrôleur ne fixe pas le prix"
    decide(@toy, "market")
    assert @toy.reload.pricing?
    get toys_path
    assert_select "a.toy-card[href*='/toys/#{@toy.id}']", count: 0 # plus en attente de contrôle

    sign_in pricer
    get toys_path # le poste PRIX arrive sur « Prix à fixer »
    assert_select ".filter-tab-pricing.active"
    assert_select "a.toy-card[href*='/toys/#{@toy.id}']"
    get verify_toy_path(@toy)
    assert_response :redirect, "le poste PRIX ne contrôle pas"
    set_price(@toy, "9")
    assert @toy.reload.market?
    assert_equal [9, pricer], [@toy.real_price, @toy.priced_by]
  end

  test "on ne contrôle pas un jouet qu'on a valorisé : il n'est pas proposé au poste CONTROLE QUALITE" do
    both = grant_posts(create_user(post: "cq"), "cq", "valo")
    mine = create_toy(operator: both)
    touch(mine, both)
    sign_in both
    get toys_path
    assert_select "a.toy-card[href*='/toys/#{@toy.id}']"
    assert_select "a.toy-card[href*='/toys/#{mine.id}']", count: 0
    decide(mine, "market")
    assert mine.reload.pending?, "refusé par les droits"
  end

  test "refus au poste PRIX : le jouet retourne au valoriste comme un refus du contrôle, marqué PRIX" do
    pricer = grant_posts(create_user(post: "prix"), "prix")
    sign_in @admin
    decide(@toy, "market")
    sign_in pricer
    set_price(@toy, "", status: "review", quality: { causes: %w[nettoyage], comment: "Taché sous le socle", nc_slot: 2 })
    assert_redirected_to toys_path(filter: "pricing")
    assert @toy.reload.review?
    assert_nil @toy.real_price
    refusal = @toy.open_check
    assert_equal ["prix", 1, "refused", 2, pricer], [refusal.stage, refusal.round, refusal.decision, refusal.nc_slot, refusal.checker]
    assert_equal @operator, refusal.operator, "le refus compte pour le valoriste"
    assert_match(/\[PRIX\] .* a refusé au PRIX le jouet/, @toy.actions.order(:id).last.content)

    # le poste PRIX peut annuler son refus : le jouet attend de nouveau son prix
    delete cancel_refusal_toy_path(@toy), params: { quality: { cancel_comment: "Erreur de jouet" } }
    assert @toy.reload.pricing?

    # refusé pour de bon : le valoriste le reprend, puis il repasse au contrôle
    set_price(@toy, "", status: "review", quality: { causes: %w[nettoyage], comment: "Taché", nc_slot: 2 })
    sign_in @operator
    get edit_toy_path(@toy)
    assert_select ".quality-round--past .quality-round-title", text: /refusé au PRIX/
    patch toy_path(@toy), params: { toy: { clean: "1", photo: photo_upload } }
    assert @toy.reload.pending?
  end

  test "le poste PRIX ne jette pas un jouet, et un jouet vendu ne change plus de prix" do
    sign_in @admin
    decide(@toy, "market")
    set_price(@toy, "", status: "suppr", quality: { causes: %w[securite], comment: "Dangereux" })
    assert @toy.reload.pricing?
    set_price(@toy, "7")
    @toy.update!(sold: true)
    set_price(@toy, "70")
    assert_equal 7, @toy.reload.real_price
  end
end
