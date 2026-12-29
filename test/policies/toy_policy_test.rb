require "test_helper"

class ToyPolicyTest < ActiveSupport::TestCase
  setup do
    @admin    = create_user(admin: true)
    @creator  = create_user
    @stranger = create_user
    @toy      = create_toy
    touch(@toy, @creator)
  end

  test "scope : l'admin voit tous les jouets" do
    other_toy = create_toy
    resolved = ToyPolicy::Scope.new(@admin, Toy.all).resolve
    assert_includes resolved, @toy
    assert_includes resolved, other_toy
  end

  test "scope : un employé ne voit que les jouets qu'il a touchés" do
    other_toy = create_toy
    resolved = ToyPolicy::Scope.new(@creator, Toy.all).resolve
    assert_includes resolved, @toy
    assert_not_includes resolved, other_toy
  end

  test "show : admin et créateur oui, étranger non" do
    assert ToyPolicy.new(@admin, @toy).show?
    assert ToyPolicy.new(@creator, @toy).show?
    assert_not ToyPolicy.new(@stranger, @toy).show?
  end

  test "update/destroy : admin et créateur oui, un étranger non" do
    assert ToyPolicy.new(@admin, @toy).update?
    assert ToyPolicy.new(@admin, @toy).destroy?
    assert ToyPolicy.new(@creator, @toy).update?
    assert ToyPolicy.new(@creator, @toy).destroy?
    assert_not ToyPolicy.new(@stranger, @toy).update?
    assert_not ToyPolicy.new(@stranger, @toy).destroy?
  end

  test "verify et confirm_verify : admin et chargé qualité, pas le valoriste" do
    assert ToyPolicy.new(@admin, @toy).verify?
    assert ToyPolicy.new(@admin, @toy).confirm_verify?
    assert ToyPolicy.new(create_user(post: "charge_qualite"), @toy).verify?
    assert_not ToyPolicy.new(@creator, @toy).verify?
    assert_not ToyPolicy.new(@creator, @toy).confirm_verify?
  end

  test "poste CONTROLE QUALITE : jouets en attente de ses catégories, jamais le sien" do
    controller = create_user(post: "cq")
    assert_not ToyPolicy.new(controller, @toy).verify?, "catégorie non cochée"
    assert_not_includes ToyPolicy::Scope.new(controller, Toy.all).resolve, @toy, "caché de ses listes"

    controller.skills.create!(category: @toy.category, post: "cq")
    controller = User.find(controller.id).tap { |u| u.current_post = "cq" }
    assert ToyPolicy.new(controller, @toy).verify?
    assert ToyPolicy.new(controller, @toy).edit_refusal?
    assert_includes ToyPolicy::Scope.new(controller, Toy.all).resolve, @toy
    assert_not ToyPolicy.new(controller, @toy).update?, "le contrôleur ne valorise pas"
    assert_not ToyPolicy.new(controller, @toy).reassign?, "confier un jouet : chargé qualité et admin"

    @toy.update!(operator: controller)
    assert_not ToyPolicy.new(controller, @toy).verify?, "on ne contrôle pas un jouet qu'on a valorisé"
    assert ToyPolicy.new(@admin, @toy.tap { |t| t.operator = @admin }).verify?, "sauf admin et chargé qualité"

    @toy.update!(operator: nil, status: "arbitrage")
    assert_not ToyPolicy.new(controller, @toy).verify?, "l'arbitrage reste au chargé qualité et à l'admin"
  end

  test "un admin ou un chargé qualité à un poste d'atelier n'a que les droits de ce poste" do
    helper = create_user(admin: true, post: "valo")
    assert ToyPolicy.new(helper, @toy).new?
    assert_not ToyPolicy.new(helper, @toy).verify?
    assert_not ToyPolicy.new(helper, @toy).purge_deleted?
    assert_not_includes ToyPolicy::Scope.new(helper, Toy.all).resolve, @toy, "il ne voit que ses jouets"
  end

  test "sans poste : on ne sort pas de jouet, on ne contrôle pas" do
    nobody = create_user.tap { |u| u.current_post = nil }
    assert_not ToyPolicy.new(nobody, @toy).new?
    assert_not ToyPolicy.new(nobody, @toy).verify?
    assert_not ToyPolicy.new(nobody, @toy).update?
  end

  test "actions de prix IA : réservées à l'admin" do
    assert ToyPolicy.new(@admin, @toy).refresh_price?
    assert ToyPolicy.new(@admin, @toy).purge_deleted?
    assert_not ToyPolicy.new(@creator, @toy).refresh_price?
    assert_not ToyPolicy.new(@creator, @toy).purge_deleted?
  end

  test "sortir ou jeter un jouet à la sortie de la caisse : poste VALO (et admin)" do
    assert ToyPolicy.new(@creator, @toy).quick_discard?
    assert ToyPolicy.new(@creator, @toy).new?
    assert ToyPolicy.new(@admin, @toy).quick_discard?
    assert_not ToyPolicy.new(create_user(post: "tri"), @toy).new?
    assert_not ToyPolicy.new(create_user(post: "cq"), @toy).quick_discard?
    assert_not ToyPolicy.new(create_user(post: "charge_qualite"), @toy).new?, "le chargé qualité ne valorise pas à ce poste"
  end
end
