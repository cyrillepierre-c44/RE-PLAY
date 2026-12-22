require "test_helper"

class CategoryTest < ActiveSupport::TestCase
  test "catégorie retirée : plus proposée, ses anciens jouets et caisses restent, ses caisses ne donnent plus de catégorie" do
    old = Category.create!(name: "Lego & Playmobil", retired: true)
    lego = Category.create!(name: "Petites briques LEGO")
    assert_not_includes Category.for_toys, old
    assert_not_includes Category.selectable, old
    assert_includes Category.selectable, mixed_category

    refused = Box.new(category: old)
    assert_not refused.valid?
    assert_includes refused.errors.attribute_names, :category

    box = create_box(category: lego)
    box.update_columns(category_id: old.id) # ancienne caisse restée dans la catégorie retirée
    assert box.reload.valid?
    assert_nil box.toy_category
    toy = Toy.new(box: box, category: old)
    assert_not toy.valid?
    assert_includes toy.errors.attribute_names, :category

    sold = create_toy(box: box, category: lego, status: "market")
    sold.update_columns(category_id: old.id) # ancien jouet resté dans la catégorie retirée
    assert sold.reload.valid?
    sold.category = lego
    assert sold.valid?
  end

  test "familles et temps de gamme provisoires des nouvelles catégories de construction" do
    names = ["Playmobil", "Petites briques LEGO", "Briques : Mega Bloks, Abrick", "Briques : Duplo", "Autres jeux de construction"]
    assert_equal ["construction"], names.map { |name| Category.family_key(name) }.uniq
    names.each { |name| Category.create!(name: name) }
    Category.fill_provisional_gammes!
    assert_equal [35, 35, 35, 35, 75], names.map { |name| Category.find_by!(name: name).gamme_minutes.to_i }
  end
end
