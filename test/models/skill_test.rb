require "test_helper"

class SkillTest < ActiveSupport::TestCase
  test "une case cochée dans la colonne d'un poste donne droit au poste" do
    user = create_user
    assert_empty user.posts

    user.skills.create!(category: default_category, post: "valo")
    user.skills.create!(category: default_category, post: "prix")
    assert_equal %w[valo prix], user.posts
  end

  test "admin et chargé qualité peuvent tenir tous les postes sans case cochée" do
    assert_equal Skill::POSTS.keys, create_user(admin: true).posts
    manager = create_user
    manager.update!(quality_manager: true)
    assert_equal Skill::POSTS.keys, manager.posts
  end

  test "une case ne se coche qu'une fois, et seulement pour un poste connu" do
    user = create_user
    user.skills.create!(category: default_category, post: "tri")
    assert_not user.skills.build(category: default_category, post: "tri").valid?
    assert_not user.skills.build(category: default_category, post: "admin").valid?
  end

  test "« Grosses pièces » ne concerne que le TRI ; une catégorie retirée n'est pas dans la matrice" do
    user = create_user
    assert user.skills.build(category: mixed_category, post: "tri").valid?
    assert_not user.skills.build(category: mixed_category, post: "valo").valid?

    retired = Category.create!(name: "Lego & Playmobil", retired: true)
    assert_not_includes Skill.categories, retired
  end

  test "catégories par ordre alphabétique, les âges dans l'ordre des nombres" do
    ["Jeux de société 12 ans et +", "Jeux de société 7 à 11 ans", "Déguisements", "Jeux de société 0 à 6 ans"].each do |name|
      Category.create!(name: name)
    end
    names = Skill.categories.map(&:name)
    assert_equal ["Déguisements", "Jeux de société 0 à 6 ans", "Jeux de société 7 à 11 ans", "Jeux de société 12 ans et +"],
                 names & ["Déguisements", "Jeux de société 0 à 6 ans", "Jeux de société 7 à 11 ans", "Jeux de société 12 ans et +"]
  end
end
