require "test_helper"

class WorkSessionTest < ActiveSupport::TestCase
  def at(hour, minute = 0) = Time.zone.local(2026, 12, 29, hour, minute)

  test "la déconnexion automatique qui suit : 13h00, 17h00, puis minuit" do
    assert_equal at(13), WorkSession.cutoff_after(at(8, 30))
    assert_equal at(17), WorkSession.cutoff_after(at(13))
    assert_equal at(17), WorkSession.cutoff_after(at(14, 10))
    assert_equal Time.zone.local(2026, 12, 30), WorkSession.cutoff_after(at(18))
  end

  test "postes proposés à la connexion : ceux de la matrice, plus le rôle" do
    operator = create_user
    assert_empty operator.login_posts
    operator.skills.create!(category: default_category, post: "valo")
    assert_equal %w[valo], operator.login_posts

    assert_equal %w[tri valo cq prix admin], create_user(admin: true).login_posts
    manager = create_user
    manager.update!(quality_manager: true)
    assert_equal %w[tri valo cq prix charge_qualite], manager.login_posts
  end

  test "changer de poste ferme la session précédente" do
    user = create_user(admin: true)
    first = WorkSession.start!(user, "valo", at(9))
    second = WorkSession.start!(user, "cq", at(10, 30))

    assert_equal at(10, 30), first.reload.ended_at
    assert_equal second, WorkSession.current_for(user, at(11))
    assert_equal at(13), second.ends_at
  end

  test "une session oubliée ouverte s'arrête à la déconnexion automatique" do
    user = create_user(admin: true)
    session = WorkSession.start!(user, "tri", at(9))

    assert_nil WorkSession.current_for(user, at(13, 5)), "plus de poste en cours après 13h00"
    WorkSession.close_all!(user, at(14))
    assert_equal at(13), session.reload.ended_at
  end

  test "poste inconnu refusé" do
    assert_not WorkSession.new(user: create_user, post: "chef", started_at: Time.current).valid?
  end
end
