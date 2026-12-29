require "test_helper"

class BoxesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user(post: "tri")
    @box  = create_box
  end

  test "redirige vers la connexion sans session" do
    get boxes_path
    assert_redirected_to new_user_session_path
  end

  test "index accessible connecté" do
    sign_in @user
    get boxes_path
    assert_response :success
  end

  test "show accessible à tout utilisateur connecté" do
    sign_in @user
    get box_path(@box)
    assert_response :success
  end

  test "jauge de progression : jouets sortis sur jouets annoncés, tous opérateurs confondus" do
    box = Box.create!(category: default_category, status: "pending", nb_toys: 4)
    create_toy(box: box)                       # celui d'un collègue : invisible en liste, compté dans la jauge
    create_toy(box: box, status: "suppr")      # écarté : sorti quand même
    mine = create_toy(box: box)
    touch(mine, @user)
    Toy.new(box: box, status: "draft").save(validate: false) # brouillon : pas compté
    sign_in @user
    get box_path(box)
    assert_select ".box-progress-head strong", text: "3"
    assert_select ".box-progress-head", text: %r{3\s*/ 4 jouets}
    assert_select "h2", text: /Mes jouets · 1/
    assert_select ".box-progress-fill[style*='width: 75%']"
    assert_select "a.toy-card", count: 1

    create_toy(box: box)
    get box_path(box)
    assert_select ".box-progress--done .fa-circle-check"
    assert_select ".box-progress--over", count: 0

    # un jouet de plus qu'annoncé : alerte rouge, plus de coche verte
    create_toy(box: box)
    get box_path(box)
    assert_select ".box-progress--over .fa-triangle-exclamation"
    assert_select ".box-progress .fa-circle-check", count: 0
    assert_select ".box-progress-fill[style*='width: 100%']"
    Toy.where(box: box).last.destroy

    # la jauge figure aussi sur la carte de la caisse, dans la liste
    get boxes_path
    assert_select "a.box-card[href*='/boxes/#{box.id}'] .box-progress--compact .box-progress-head", text: %r{4\s*/ 4 jouets}
  end

  test "création d'une caisse" do
    sign_in @user
    assert_difference("Box.count", 1) do
      post boxes_path, params: { box: { category_id: default_category.id, nb_toys: 5 } }
    end
    assert_response :redirect
    assert Box.last.pending?
  end

  test "catégorie retirée : absente des listes de la caisse, sauf pour une caisse qui l'a déjà" do
    sign_in @user
    old = Category.create!(name: "Lego & Playmobil", retired: true)

    get new_box_path
    assert_select "select#box_category_id option", text: "Lego & Playmobil", count: 0
    assert_select "select#box_category_id option", text: default_category.name

    assert_no_difference("Box.count") do
      post boxes_path, params: { new_flow: true, box: { category_id: old.id } }
    end
    assert_response :unprocessable_entity

    box = create_box
    Action.create!(user: @user, actionable: box, content: "a créé la caisse")
    get edit_box_path(box)
    assert_select "select#box_category_id option", text: "Lego & Playmobil", count: 0

    box.update_columns(category_id: old.id) # ancienne caisse de la catégorie retirée
    get edit_box_path(box)
    assert_select "select#box_category_id option[selected]", text: "Lego & Playmobil"
    patch box_path(box), params: { box: { nb_toys: 7 } }
    assert_equal [old.id, 7], [box.reload.category_id, box.nb_toys]
  end

  # ── Brouillons ──────────────────────────────────────────────────────────

  test "création en deux étapes : brouillon après l'étape 1, en cours après l'étape 2" do
    sign_in @user
    post boxes_path, params: { new_flow: true, box: { category_id: default_category.id } }
    draft = Box.last
    assert draft.draft?
    assert_redirected_to edit_box_path(draft, new: true)

    get boxes_path
    assert_select ".draft-chip-id", text: "C#{draft.id}"
    assert_select "a.box-card[href*='/boxes/#{draft.id}']", count: 0
    get box_path(draft)
    assert_redirected_to edit_box_path(draft, new: true)

    # étape 2 : les neuf vérifications du tri sont exigées pour enregistrer
    assert_select "input[name='box[tri_checks][]'][type=checkbox]", count: 0 # (page précédente : redirection)
    stub_const(Box, :TRI_CHECKS_REQUIRED, true) do
      get edit_box_path(draft, new: true)
      assert_select "input[name='box[tri_checks][]'][type=checkbox]", count: QualityCause::TRI_CHECKS.size
      assert_select ".tri-checklist-soon", count: 0
      assert_select "form[data-tri-checklist-required-value=true]"
      patch box_path(draft), params: { box: { nb_toys: 3, tri_checks: QualityCause::TRI_CHECK_KEYS.first(8) } }
      assert_response :unprocessable_entity
      assert draft.reload.draft?
      assert_select ".alert", text: /Cochez toutes les vérifications du tri/
      assert_select "input[name='box[tri_checks][]'][checked]", count: 8 # la saisie est conservée

      patch box_path(draft), params: { box: { nb_toys: 3, tri_checks: QualityCause::TRI_CHECK_KEYS } }
    end
    assert draft.reload.pending?
    assert draft.tri_checked?
    get box_path(draft)
    assert_select ".tri-verified", text: /Tri vérifié/

    # une caisse déjà enregistrée se modifie sans que la liste soit exigée
    touch(@box, @user)
    patch box_path(@box), params: { box: { nb_toys: 7 } }
    assert_redirected_to box_path(@box)
    assert_equal 7, @box.reload.nb_toys
  end

  # PROVISOIRE : à retirer quand Box::TRI_CHECKS_REQUIRED repasse à true.
  test "vérifications du tri provisoirement facultatives : la caisse s'enregistre sans tout cocher" do
    assert_not Box::TRI_CHECKS_REQUIRED
    sign_in @user
    post boxes_path, params: { new_flow: true, box: { category_id: default_category.id } }
    draft = Box.last
    get edit_box_path(draft, new: true)
    assert_select "input[name='box[tri_checks][]'][type=checkbox]", count: QualityCause::TRI_CHECKS.size
    assert_select ".tri-checklist--optional .tri-checklist-soon", text: /dépendront de la\s+catégorie de jouets/
    assert_select "form[data-tri-checklist-required-value=false]"

    patch box_path(draft), params: { box: { nb_toys: 3, tri_checks: QualityCause::TRI_CHECK_KEYS.first(2) } }
    assert_redirected_to box_path(draft)
    assert draft.reload.pending?
    assert_equal 2, draft.tri_checks.size
    get box_path(draft)
    assert_select ".tri-verified", count: 0

    post boxes_path, params: { new_flow: true, box: { category_id: default_category.id } }
    patch box_path(Box.last), params: { box: { nb_toys: 3, tri_checks: [""] } }
    assert Box.last.pending?
  end

  test "une caisse en brouillon n'apparaît pas chez un autre employé" do
    sign_in @user
    post boxes_path, params: { new_flow: true, box: { category_id: default_category.id } }
    sign_out @user
    sign_in create_user
    get boxes_path
    assert_select ".draft-chip", count: 0
    get box_path(Box.last)
    assert_redirected_to boxes_path
  end

  test "la flèche retour de l'étape 2 supprime la caisse en brouillon et son historique" do
    sign_in @user
    post boxes_path, params: { new_flow: true, box: { category_id: default_category.id } }
    draft = Box.last
    follow_redirect!
    assert_select "form[action='#{box_path(draft)}'] input[name=_method][value=delete]"
    assert_difference(["Box.count", "Action.count"], -1) { delete box_path(draft) }
    assert_redirected_to boxes_path
  end

  test "un jouet en brouillon ne bloque pas la suppression de la caisse et disparaît avec elle" do
    sign_in @user, post: "valo"
    touch(@box, @user)
    get new_box_toy_path(@box)
    sign_in @user, post: "tri"
    assert_difference("Toy.count", -1) { delete box_path(@box) }
    assert @box.reload.suppr?
  end

  test "création d'une caisse Grosses pièces" do
    mixed_category
    sign_in @user
    assert_difference("Box.count", 1) do
      post boxes_path, params: { box: { category_id: mixed_category.id } }
    end
    assert_equal mixed_category, Box.last.category
  end

  test "show d'une caisse Grosses pièces avec un jouet sans catégorie" do
    box = create_box(category: mixed_category)
    toy = Toy.new(box: box)
    toy.save(validate: false)
    sign_in create_user(admin: true)
    get box_path(box)
    assert_response :success
    assert_includes response.body, "À choisir"
  end

  test "blocage par catégorie au TRI : pas de caisse pour une catégorie non cochée" do
    sign_in @user
    closed = Category.create!(name: "Puzzle") # créée après : pas dans sa matrice
    assert_no_difference("Box.count") { post boxes_path, params: { new_flow: true, box: { category_id: closed.id } } }
    assert_response :unprocessable_entity
    assert_match "ne vous est pas ouverte", response.body

    get new_box_path
    assert_select "select#box_category_id option", text: "Puzzle", count: 0
  end

  test "un valoriste ne crée pas de caisse et ne voit que les caisses de ses catégories" do
    closed_box = create_box(category: Category.create!(name: "Puzzle"))
    valoriste = create_user
    sign_in valoriste # TRI et VALO cochés pour les catégories du moment
    valoriste.skills.where(category: closed_box.category).destroy_all

    get new_box_path
    assert_redirected_to root_path
    get boxes_path
    assert_select "a[href='#{box_path(@box)}']"
    assert_select "a[href='#{box_path(closed_box)}']", count: 0
    get new_box_toy_path(closed_box)
    assert_redirected_to boxes_path
    assert_match "ne vous est pas ouverte", flash[:alert]
    assert_empty closed_box.toys
  end
end
