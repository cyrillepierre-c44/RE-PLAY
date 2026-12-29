require "test_helper"

# Hors du poste VALO, un bandeau rappelle à la personne ses jouets refusés ; au TRI il n'y a
# pas de liste de jouets (demandé par Cyrille le 29/12/2026).
class ReworkReminderTest < ActionDispatch::IntegrationTest
  setup do
    @zoe = create_user(email: "zoe.martin@example.com")
    @toy = create_toy(operator: @zoe)
    touch(@toy, @zoe)
    grant_posts(@zoe, "tri", "valo", "cq")
    QualityControl.new(@toy, checker: create_user(admin: true)).decide(outcome: "review", causes: %w[nettoyage],
                                                                       comment: "Encore sale", nc_slot: 7)
  end

  test "au TRI : le bandeau donne le jouet et sa place, pas de liste de jouets" do
    sign_in @zoe, post: "tri"
    get boxes_path
    assert_select ".rework-banner strong", "1 jouet à reprendre"
    assert_select ".rework-banner-toy", /J#{@toy.id}/
    assert_select ".rework-banner .toy-card-nc-slot", /NC 7/
    assert_select ".rework-banner.is-late", count: 0
    assert_select "a.bottom-tab[href='#{toys_path}']", count: 0

    get toys_path(filter: "review")
    assert_redirected_to boxes_path

    @toy.quality_checks.last.update_columns(created_at: 10.days.ago)
    get boxes_path
    assert_select ".rework-banner.is-late", /dont 1 en retard/
  end

  test "au contrôle qualité : le bandeau aussi ; à la VALO et sans jouet refusé : pas de bandeau" do
    sign_in @zoe, post: "cq"
    get toys_path
    assert_select ".rework-banner", 1
    assert_select "a.bottom-tab[href='#{toys_path}']", 1

    sign_in @zoe, post: "valo"
    get boxes_path
    assert_select ".rework-banner", count: 0

    sign_in create_user, post: "tri"
    get boxes_path
    assert_select ".rework-banner", count: 0
  end
end
