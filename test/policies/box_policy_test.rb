require "test_helper"

class BoxPolicyTest < ActiveSupport::TestCase
  setup do
    @admin    = create_user(admin: true)
    @toucher  = create_user(post: "tri")
    @stranger = create_user(post: "tri")
    @box      = create_box
    touch(@box, @toucher)
  end

  test "scope : tout le monde voit toutes les caisses, sauf au poste VALO" do
    resolved = BoxPolicy::Scope.new(@stranger, Box.all).resolve
    assert_includes resolved, @box
  end

  test "scope au poste VALO : seulement les caisses des catégories cochées, plus celles sans catégorie de jouet" do
    valoriste = create_user(post: "valo")
    puzzle_box = create_box(category: Category.create!(name: "Puzzle"))
    mixed_box = create_box(category: mixed_category)
    valoriste.skills.create!(category: puzzle_box.category, post: "valo")

    resolved = BoxPolicy::Scope.new(valoriste, Box.all).resolve
    assert_includes resolved, puzzle_box
    assert_includes resolved, mixed_box, "« Grosses pièces » : la catégorie se choisit sur le jouet"
    assert_not_includes resolved, @box, "catégorie non cochée : la caisse n'apparaît pas"
    assert_not @box.open_to?(valoriste)
    assert_includes BoxPolicy::Scope.new(create_user(admin: true, post: "valo"), Box.all).resolve, @box,
                    "un admin qui aide à la VALO a toutes les catégories"
  end

  test "créer une caisse : poste TRI (avec chargé qualité et admin), pour une catégorie cochée" do
    sorter = create_user(post: "tri")
    assert BoxPolicy.new(sorter, Box.new).new?
    assert BoxPolicy.new(sorter, Box.new(category: default_category)).create?
    assert_not BoxPolicy.new(create_user(post: "valo"), Box.new).new?, "un valoriste ne crée plus de caisse"
    assert BoxPolicy.new(@admin, Box.new(category: default_category)).create?
    assert_not BoxPolicy.new(create_user(admin: true, post: "cq"), Box.new).new?, "un admin au poste CQ n'a que ce poste"
  end

  test "show : ouvert à tout utilisateur authentifié (choix métier)" do
    assert BoxPolicy.new(@stranger, @box).show?
  end

  test "update/destroy : admin ou utilisateur ayant touché la caisse" do
    assert BoxPolicy.new(@admin, @box).update?
    assert BoxPolicy.new(@toucher, @box).update?
    assert_not BoxPolicy.new(@stranger, @box).update?

    assert BoxPolicy.new(@admin, @box).destroy?
    assert BoxPolicy.new(@toucher, @box).destroy?
    assert_not BoxPolicy.new(@stranger, @box).destroy?
  end

  test "restore : admin ou utilisateur ayant touché la caisse" do
    assert BoxPolicy.new(@admin, @box).restore?
    assert BoxPolicy.new(@toucher, @box).restore?
    assert_not BoxPolicy.new(@stranger, @box).restore?
  end

  test "toggle_empty : tout le monde peut marquer une caisse vide, sauf un brouillon" do
    assert BoxPolicy.new(@admin, @box).toggle_empty?
    assert BoxPolicy.new(@toucher, @box).toggle_empty?
    assert BoxPolicy.new(create_user(post: "valo"), @box).toggle_empty?
    assert BoxPolicy.new(@stranger, @box).toggle_empty?, "un valoriste ou un opérateur du TRI qui n'a jamais touché la caisse"

    @box.update_columns(status: "draft")
    assert_not BoxPolicy.new(@stranger, @box).toggle_empty?
  end
end
