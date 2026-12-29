require "test_helper"
require "rake"

# Reprise de la matrice de compétences avant la mise en production des postes.
class SkillsSeedTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("skills:seed")
    Rake::Task["skills:seed"].reenable
    default_category
    Category.create!(name: "Grosses pièces", mixed: true)
    @kept = create_user(email: "gilles.malandrin@enjoue.org", admin: true)
    @sarah = create_user(email: "sarah.benhommane@enjoue.org", admin: true)
    @checker = create_user(email: "ancien.admin@enjoue.org", admin: true)
    @operator = create_user(email: "une.valoriste@enjoue.org")
  end

  test "essai à blanc : rien n'est écrit" do
    ENV["DRY"] = "1"
    assert_output(/Essai : rien n'a été écrit/) { Rake::Task["skills:seed"].invoke }
    assert_equal 0, Skill.count
    assert @checker.reload.admin?
    assert_not @sarah.reload.quality_manager?
  ensure
    ENV.delete("DRY")
  end

  test "les anciens admins gardent contrôle et prix mais ne sont plus admin ; Sarah devient chargée qualité" do
    assert_output(/ancien\.admin@enjoue\.org : TRI, VALO, CONTROLE QUALITE, PRIX .* n'est plus admin/) { Rake::Task["skills:seed"].invoke }

    assert @kept.reload.admin?
    assert_empty @kept.skills
    assert_equal [false, true], [@sarah.reload.admin?, @sarah.quality_manager?]
    assert_not @checker.reload.admin?
    assert_equal %w[cq prix tri valo], @checker.posts.sort
    assert_equal %w[tri valo], @operator.reload.posts.sort
    assert_equal %w[tri], @checker.skills.joins(:category).where(categories: { mixed: true }).pluck(:post) # Grosses pièces : TRI seulement

    # relancée : rien ne change, et l'ancien admin garde contrôle et prix
    Rake::Task["skills:seed"].reenable
    assert_no_difference "Skill.count" do
      assert_output(/Terminé/) { Rake::Task["skills:seed"].invoke }
    end
    assert_equal %w[cq prix tri valo], @checker.reload.posts.sort
  end
end
