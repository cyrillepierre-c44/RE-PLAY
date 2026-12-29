require "test_helper"

class PostChoiceTest < ActionDispatch::IntegrationTest
  def log_in(user)
    post user_session_path, params: { user: { email: user.email, password: "motdepasse" } }
  end

  test "à la connexion, une personne qui a plusieurs postes choisit le sien" do
    admin = create_user(admin: true)
    log_in admin
    follow_redirect!
    assert_redirected_to post_choice_path
    follow_redirect!
    assert_select "button.post-choice-btn", 5
    assert_select "button.post-choice-btn--admin", /ADMIN/

    post post_choice_path, params: { post: "cq" }
    assert_redirected_to root_path
    assert_equal "cq", WorkSession.current_for(admin).post
    get toys_path
    assert_response :success
    assert_select ".post-chip--cq"
  end

  test "après le choix, on arrive sur la page demandée" do
    admin = create_user(admin: true)
    log_in admin
    get boxes_path
    assert_redirected_to post_choice_path
    post post_choice_path, params: { post: "tri" }
    assert_redirected_to boxes_path
  end

  test "changer de poste par le bouton de la barre : le temps est compté à part" do
    admin = create_user(admin: true)
    sign_in admin, post: "tri"
    get post_choice_path
    assert_select "button.post-choice-btn.is-current", /TRI/

    post post_choice_path, params: { post: "valo" }
    assert_equal %w[tri valo], admin.work_sessions.order(:id).pluck(:post)
    assert_not_nil admin.work_sessions.order(:id).first.ended_at
  end

  test "un seul poste : pris d'office, sans fenêtre" do
    operator = create_user
    operator.skills.create!(category: default_category, post: "valo")
    log_in operator
    follow_redirect!
    assert_response :success
    assert_equal "valo", WorkSession.current_for(operator).post
  end

  test "aucune case cochée : rien n'est demandé" do
    operator = create_user
    log_in operator
    follow_redirect!
    assert_response :success
    assert_empty operator.work_sessions
  end

  test "un poste qui n'est pas ouvert à la personne est refusé" do
    operator = create_user
    operator.skills.create!(category: default_category, post: "valo")
    operator.skills.create!(category: default_category, post: "tri")
    log_in operator
    post post_choice_path, params: { post: "admin" }
    assert_redirected_to post_choice_path
    assert_empty operator.work_sessions
  end

  test "déconnexion automatique à 13h00 : la session de travail est fermée, on se reconnecte" do
    admin = create_user(admin: true)
    travel_to Time.zone.local(2026, 12, 29, 9, 0) do
      log_in admin
      post post_choice_path, params: { post: "valo" }
    end
    travel_to Time.zone.local(2026, 12, 29, 12, 59) do
      get toys_path
      assert_response :success
    end
    travel_to Time.zone.local(2026, 12, 29, 13, 31) do
      get toys_path
      assert_redirected_to new_user_session_path
      assert_match "Déconnexion automatique de 13h00", flash[:alert]
      assert_nil session[:signed_in_at] # sinon la reconnexion serait aussitôt redéconnectée
      assert_equal Time.zone.local(2026, 12, 29, 13, 0), admin.work_sessions.sole.ended_at

      get toys_path
      assert_redirected_to new_user_session_path, "vraiment déconnecté"
      log_in admin
      get toys_path
      assert_redirected_to post_choice_path, "le poste est redemandé à la reprise"
    end
  end

  test "un formulaire envoyé juste après 13h00 est encore enregistré" do
    admin = create_user(admin: true)
    travel_to Time.zone.local(2026, 12, 29, 9, 0) do
      log_in admin
      post post_choice_path, params: { post: "admin" }
    end
    travel_to Time.zone.local(2026, 12, 29, 13, 1) do
      employee = create_user
      patch disable_user_path(employee)
      assert employee.reload.disabled?
    end
  end

  test "se déconnecter ferme la session de travail" do
    admin = create_user(admin: true)
    log_in admin
    post post_choice_path, params: { post: "prix" }
    delete destroy_user_session_path
    assert_not_nil admin.work_sessions.sole.ended_at
  end
end
