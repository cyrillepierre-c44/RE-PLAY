require "test_helper"

# Connexion par QR code, en plus du mot de passe (lot 6 des postes).
class QrLoginTest < ActionDispatch::IntegrationTest
  setup do
    default_category
    @zoe = create_user(email: "zoe.martin@example.com")
    grant_posts(@zoe, "tri", "valo")
  end

  test "le QR code connecte sans mot de passe et mène au choix du poste" do
    token = @zoe.create_qr_token!
    get qr_login_path
    assert_response :success
    assert_select "form[action='#{qr_login_path}'] input[name=token]"

    post qr_login_path, params: { token: token }
    assert_redirected_to root_path
    follow_redirect!
    assert_redirected_to post_choice_path
  end

  test "un mauvais QR code, un compte désactivé ou un admin ne se connectent pas" do
    post qr_login_path, params: { token: "nimportequoi" }
    assert_redirected_to qr_login_path
    assert_match "ne marche pas", flash[:alert]

    token = @zoe.create_qr_token!
    @zoe.update!(disabled: true)
    post qr_login_path, params: { token: token }
    assert_redirected_to qr_login_path

    @zoe.update!(disabled: false)
    @zoe.update_columns(admin: true) # jeton resté en base par un autre chemin : refusé quand même
    post qr_login_path, params: { token: token }
    assert_redirected_to qr_login_path
    get toys_path
    assert_redirected_to new_user_session_path
  end

  test "le QR code ne dépend pas du mot de passe ; le refaire annule l'ancien ; devenir admin le supprime" do
    old = @zoe.create_qr_token!
    @zoe.update!(password: "un-nouveau-mot-de-passe", password_confirmation: "un-nouveau-mot-de-passe")
    assert_equal @zoe, User.find_by_qr_token(old)

    fresh = @zoe.create_qr_token!
    assert_nil User.find_by_qr_token(old)
    assert_equal @zoe, User.find_by_qr_token(fresh)
    assert_not_includes @zoe.reload.attributes.values, fresh # seule l'empreinte est en base

    @zoe.update!(admin: true)
    assert_not @zoe.reload.qr_code?
    assert_raises(ArgumentError) { @zoe.create_qr_token! }
  end

  test "pas de QR code pour le chargé qualité : sa carte cesse de marcher quand il le devient" do
    token = @zoe.create_qr_token!
    @zoe.update!(quality_manager: true)
    assert_not @zoe.reload.qr_code?
    assert_nil User.find_by_qr_token(token)
    assert_raises(ArgumentError) { @zoe.create_qr_token! }

    sign_in create_user(admin: true)
    get users_path
    assert_select "a[href='#{qr_code_user_path(@zoe)}']", count: 0
    get qr_code_user_path(@zoe)
    assert_response :redirect
  end

  test "le chargé qualité crée le badge, affiché une seule fois ; un opérateur ne peut pas" do
    manager = create_user(post: "charge_qualite")
    manager.update!(quality_manager: true)
    sign_in manager
    get qr_code_user_path(@zoe)
    assert_select "button", /Créer le QR code/

    post qr_code_user_path(@zoe)
    assert_response :success
    assert_select ".qr-badge", 1
    assert_select ".qr-badge-name", "Zoe Martin"
    assert_select ".qr-badge svg.qr-svg"
    assert @zoe.reload.qr_code?

    get qr_code_user_path(@zoe)
    assert_select "svg.qr-svg", count: 0
    assert_select "button", /Refaire le QR code/
    delete qr_code_user_path(@zoe)
    assert_not @zoe.reload.qr_code?

    admin = create_user(admin: true)
    post qr_code_user_path(admin)
    assert_redirected_to root_path # pas de QR code pour un admin

    sign_in create_user
    post qr_code_user_path(@zoe)
    assert_redirected_to root_path
    assert_not @zoe.reload.qr_code?
  end

  test "planche de cartes : comptes actifs sans QR code, hors admins et chargé qualité ; tout refaire annule les anciens" do
    leo = create_user(email: "leo.petit@example.com")
    old = leo.create_qr_token!
    gone = create_user(email: "parti@example.com")
    gone.update!(disabled: true)
    manager = create_user(email: "sarah.qualite@example.com")
    manager.update!(quality_manager: true)
    sign_in create_user(admin: true)

    get users_path
    assert_select ".qr-missing-btn", /les 1 cartes QR code manquantes/
    post qr_codes_users_path
    assert_response :success
    assert_select ".qr-sheet", 1
    assert_select ".qr-badge-name", "Zoe Martin"
    assert_select ".qr-badge", 1 # ni Leo (déjà fait), ni le compte désactivé, ni l'admin, ni la chargée qualité
    assert_no_changes -> { leo.reload.qr_token_digest } do
      post qr_codes_users_path
      assert_redirected_to users_path
    end

    post qr_codes_users_path(all: 1)
    assert_select ".qr-badge-name", "Leo Petit"
    assert_select ".qr-badge", 2
    assert_nil User.find_by_qr_token(old)

    # 30 personnes de plus : 24 cartes par page A4, donc deux pages
    30.times { |i| create_user(email: "personne#{i}.test@example.com") }
    post qr_codes_users_path(all: 1)
    assert_select ".qr-sheet", 2
    assert_select ".qr-sheet:first-child .qr-badge", 24
    assert_select ".qr-badge", 32
  end
end
