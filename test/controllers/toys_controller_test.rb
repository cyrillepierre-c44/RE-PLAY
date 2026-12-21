require "test_helper"

class ToysControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @toy  = create_toy
    touch(@toy, @user)
  end

  test "redirige vers la connexion sans session" do
    get toys_path
    assert_redirected_to new_user_session_path
  end

  test "index accessible connecté" do
    sign_in @user
    get toys_path
    assert_response :success
  end

  test "show accessible au créateur du jouet" do
    sign_in @user
    get toy_path(@toy)
    assert_response :success
  end

  test "show refusé à un utilisateur étranger au jouet (redirection, pas de 500)" do
    sign_in create_user
    get toy_path(@toy)
    assert_redirected_to root_path
    assert_equal "Vous n'êtes pas autorisé à effectuer cette action.", flash[:alert]
  end

  test "verify réservé à l'admin" do
    sign_in create_user(admin: true)
    get verify_toy_path(@toy)
    assert_response :success
  end

  test "verify refusé à un employé (redirection, pas de 500)" do
    sign_in @user
    get verify_toy_path(@toy)
    assert_redirected_to root_path
    assert flash[:alert].present?
  end

  test "un jouet créé depuis une caisse classique hérite de sa catégorie" do
    sign_in @user
    box = create_box
    get new_box_toy_path(box)
    assert_equal box.category, Toy.last.category
  end

  test "un jouet créé depuis une caisse Grosses pièces n'hérite d'aucune catégorie" do
    sign_in @user
    box = create_box(category: mixed_category)
    assert_difference("Toy.count", 1) { get new_box_toy_path(box) }
    toy = Toy.last
    assert_nil toy.category
    follow_redirect!
    assert_response :success
    # rien de présélectionné, et « Grosses pièces » n'est pas proposée pour un jouet
    assert_select "select#toy_category_id option[selected]", count: 0
    assert_select "select#toy_category_id option", text: "Grosses pièces", count: 0
  end

  test "jouet Grosses pièces : l'enregistrement exige de choisir une catégorie" do
    sign_in @user
    box = create_box(category: mixed_category)
    get new_box_toy_path(box)
    toy = Toy.last

    patch toy_path(toy), params: { from_new: "1", toy: { category_id: "", clean: "1" } }
    assert_response :unprocessable_entity
    assert_nil toy.reload.category
    # le formulaire réaffiché reste celui de la création, avec l'erreur visible
    assert_select "h1", text: /Nouveau jouet/
    assert_select "input[name=from_new]"
    assert_select ".invalid-feedback", text: "La catégorie doit être choisie"

    patch toy_path(toy), params: { toy: { category_id: mixed_category.id } }
    assert_response :unprocessable_entity

    patch toy_path(toy), params: { toy: { category_id: default_category.id, photo: photo_upload } }
    assert_response :redirect
    assert_equal default_category, toy.reload.category
  end

  test "jouet sans catégorie : listes, fiche et vérification s'affichent" do
    box = create_box(category: mixed_category)
    toy = Toy.new(box: box)
    toy.save(validate: false)
    sign_in create_user(admin: true)
    get toys_path
    assert_response :success
    get toy_path(toy)
    assert_response :success
    get verify_toy_path(toy)
    assert_response :success
  end

  test "jeter directement un jouet d'une caisse Grosses pièces" do
    sign_in @user
    box = create_box(category: mixed_category)
    assert_difference("Toy.count", 1) do
      post quick_discard_box_toys_path(box), params: { toy: { discard_causes: %w[trop_abime] } }
    end
    assert_nil Toy.last.category
    assert Toy.last.suppr?
  end

  # ── Brouillons ──────────────────────────────────────────────────────────

  test "nouveau jouet : le numéro est réservé en brouillon, invisible ailleurs que dans « à terminer »" do
    sign_in @user
    box = create_box
    get new_box_toy_path(box)
    draft = Toy.last
    assert draft.draft?
    assert_redirected_to edit_toy_path(draft, new: true)
    assert_not_includes Toy.waiting, draft

    get box_path(box)
    assert_select ".toy-card", count: 0
    assert_select ".draft-chip-id", text: "J#{draft.id}"
    get toys_path
    assert_select ".draft-chip-id", text: "J#{draft.id}"
    assert_select "a.toy-card[href*='/toys/#{draft.id}']", count: 0

    # la fiche d'un brouillon renvoie vers la suite de sa création
    get toy_path(draft)
    assert_redirected_to edit_toy_path(draft, new: true)
  end

  test "un brouillon n'est visible que par son créateur et l'admin" do
    sign_in @user
    box = create_box
    get new_box_toy_path(box)
    sign_out @user

    sign_in create_user
    get box_path(box)
    assert_select ".draft-chip", count: 0
    get toys_path
    assert_select ".draft-chip", count: 0
    sign_out :user

    # l'admin le voit, replié sous « brouillon des opérateurs » ; les siens restent à plat
    admin = create_user(admin: true)
    sign_in admin
    get box_path(box)
    assert_select ".draft-chip", count: 1
    assert_select ".drafts-others summary", text: /1 brouillon des opérateurs/
    assert_select ".drafts-others .draft-chip", count: 1
    get new_box_toy_path(box)
    get toys_path
    assert_select ".draft-chip", count: 2
    assert_select ".drafts-strip > .drafts-strip-items .draft-chip-id", text: "J#{Toy.last.id}"
    assert_select ".drafts-others .draft-chip", count: 1
  end

  test "le premier enregistrement transforme le brouillon en jouet en attente" do
    sign_in @user
    get new_box_toy_path(create_box)
    draft = Toy.last
    patch toy_path(draft), params: { from_new: "1", toy: { clean: "1", photo: photo_upload } }
    assert_redirected_to toy_path(draft, back_box: draft.box_id)
    assert draft.reload.pending?
  end

  test "un enregistrement refusé garde la photo qui vient d'être prise (Sentry 17/11/2026)" do
    sign_in @user
    get new_box_toy_path(create_box(category: mixed_category))
    draft = Toy.last
    patch toy_path(draft), params: { from_new: "1", toy: { category_id: "", photo: photo_upload } }
    assert_response :unprocessable_entity
    assert_not draft.reload.photo.attached?
    assert_select "img#photo-current[src*='jouet.jpg']"
    kept = css_select("input[type=hidden][name='toy[photo]']").first["value"]

    # 2e refus : la photo est renvoyée par le champ caché, elle reste affichée
    patch toy_path(draft), params: { from_new: "1", toy: { category_id: "", photo: kept } }
    assert_response :unprocessable_entity
    assert_select "img#photo-current[src*='jouet.jpg']"
    assert_select "input[type=hidden][name='toy[photo]'][value='#{kept}']"

    patch toy_path(draft), params: { from_new: "1", toy: { category_id: default_category.id, photo: kept } }
    assert_response :redirect
    assert_equal "jouet.jpg", draft.reload.photo.filename.to_s
  end

  test "caisse de construction d'avant le découpage en cinq catégories : le jouet arrive sans catégorie, à choisir" do
    sign_in @user
    construction = Category.create!(name: "Autres jeux de construction")
    old_box = create_box(category: construction)
    old_box.update_columns(created_at: Time.zone.local(2026, 12, 18, 10))
    new_box = create_box(category: construction)
    new_box.update_columns(created_at: Time.zone.local(2026, 12, 22, 10))
    assert_equal [nil, construction], [old_box.reload.toy_category, new_box.reload.toy_category]

    get new_box_toy_path(old_box)
    toy = Toy.last
    assert_nil toy.category
    patch toy_path(toy), params: { from_new: "1", toy: { category_id: "", photo: photo_upload } }
    assert_response :unprocessable_entity
    assert_select ".invalid-feedback", text: "La catégorie doit être choisie"
    patch toy_path(toy), params: { from_new: "1", toy: { category_id: construction.id, photo: photo_upload } }
    assert_response :redirect
    assert_equal construction, toy.reload.category
  end

  test "photo obligatoire : sans photo, l'enregistrement est refusé et la zone photo passe au rouge" do
    sign_in @user
    get new_box_toy_path(create_box)
    draft = Toy.last

    patch toy_path(draft), params: { from_new: "1", toy: { clean: "1" } }
    assert_response :unprocessable_entity
    assert draft.reload.draft?
    assert_select ".form-photo-dropzone--missing"
    assert_select "#photo-missing", text: /La photo est obligatoire/
    assert_no_enqueued_jobs only: PriceiaJob

    patch toy_path(draft), params: { from_new: "1", toy: { clean: "1", photo: photo_upload } }
    assert_redirected_to toy_path(draft, back_box: draft.box_id)
    # la photo déjà enregistrée suffit ensuite
    patch toy_path(draft), params: { toy: { clean: "0" } }
    assert_redirected_to toy_path(draft)
  end

  test "photo obligatoire : pas pour un jouet déjà vendu, qu'on ne peut plus photographier" do
    sign_in @user
    @toy.update!(sold: true)
    patch toy_path(@toy), params: { toy: { barcode: "123" } }
    assert_redirected_to toy_path(@toy)
  end

  test "un enregistrement refusé laisse le jouet en brouillon, flèche retour comprise" do
    sign_in @user
    get new_box_toy_path(create_box(category: mixed_category))
    draft = Toy.last
    patch toy_path(draft), params: { from_new: "1", toy: { category_id: "" } }
    assert_response :unprocessable_entity
    assert draft.reload.draft?
    assert_select "form[action='#{toy_path(draft)}'] input[name=_method][value=delete]"
  end

  test "la flèche retour du formulaire supprime le brouillon et son historique" do
    sign_in @user
    box = create_box
    get new_box_toy_path(box)
    draft = Toy.last
    follow_redirect!
    assert_select "form[action='#{toy_path(draft)}'] input[name=_method][value=delete]"

    assert_difference(["Toy.count", "Action.count"], -1) { delete toy_path(draft) }
    assert_redirected_to box_path(box)
  end

  test "supprimer un vrai jouet passe toujours par la corbeille" do
    sign_in @user
    assert_no_difference("Toy.count") { delete toy_path(@toy) }
    assert @toy.reload.suppr?
  end

  test "un brouillon ne peut pas être supprimé par un autre employé" do
    sign_in @user
    get new_box_toy_path(create_box)
    draft = Toy.last
    sign_out @user
    sign_in create_user
    assert_no_difference("Toy.count") { delete toy_path(draft) }
  end

  test "la liste est paginée : 48 cartes par page, flèches et total" do
    admin = create_user(admin: true)
    box = create_box
    50.times { create_toy(box: box) }
    sign_in admin
    get toys_path
    assert_select "a.toy-card", count: 48
    assert_select ".list-pager-label", text: %r{1\s*/ 2}
    assert_select ".list-pager a[aria-label='Page suivante'][href*='page=2']"
    get toys_path(page: 2)
    assert_select "a.toy-card", count: 3 # 51 jouets avec celui du setup
    get toys_path(page: 99)
    assert_select "a.toy-card", count: 3 # page trop grande : la dernière
    get toys_path(filter: "validated")
    assert_select ".list-pager", count: 0

    get box_path(box)
    assert_select "a.toy-card", count: 50 # la fiche d'une caisse montre tous ses jouets
  end

  test "un employé ne peut pas forcer le statut market via le formulaire" do
    sign_in @user
    patch toy_path(@toy), params: { toy: { status: "market", location: "Rayon A" } }
    assert_not_equal "market", @toy.reload.status
  end
end
