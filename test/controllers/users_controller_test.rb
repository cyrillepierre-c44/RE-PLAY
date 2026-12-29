require "test_helper"

class UsersControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = create_user(admin: true)
    @manager = create_user(email: "sarah@example.com", post: "charge_qualite")
    @manager.update!(quality_manager: true)
    @employee = create_user(email: "zoe.martin@example.com")
    @category = default_category
    Category.find_or_create_by!(name: "Puzzle")
    mixed_category
  end

  test "un opérateur n'accède ni aux comptes ni à la matrice" do
    sign_in @employee
    get users_path
    assert_redirected_to root_path
    get skills_user_path(@employee)
    assert_redirected_to root_path
    patch skills_user_path(@employee), params: { post: "cq", category_id: @category.id }
    assert_redirected_to root_path
    assert_empty @employee.skills.where(post: "cq")
  end

  test "admin et chargé qualité voient les comptes et la matrice" do
    [@admin, @manager].each do |user|
      sign_in user
      get users_path
      assert_response :success
      get skills_user_path(@employee)
      assert_response :success
      assert_select "h1", /Zoe Martin/
      assert_select "button.skill-cell", (Skill.categories.size * 4) - 3 # Grosses pièces : TRI seulement
    end
  end

  test "un clic coche la case, un second la décoche" do
    sign_in @manager
    patch skills_user_path(@employee), params: { post: "valo", category_id: @category.id }
    assert_redirected_to skills_user_path(@employee)
    skill = @employee.skills.sole
    assert_equal ["valo", @category.id, @manager.id], [skill.post, skill.category_id, skill.granted_by_id]
    assert_equal %w[valo], @employee.posts

    patch skills_user_path(@employee), params: { post: "valo", category_id: @category.id }
    assert_empty @employee.skills.reload
  end

  test "le nom du poste coche toute la colonne, puis la décoche" do
    sign_in @admin
    @employee.skills.create!(category: @category, post: "cq")
    patch skills_user_path(@employee), params: { post: "cq" }
    assert_equal Skill.categories.reject(&:mixed?).size, @employee.skills.where(post: "cq").count

    patch skills_user_path(@employee), params: { post: "cq" }
    assert_empty @employee.skills.reload
  end

  test "poste inconnu ou case réservée au TRI : refusé" do
    sign_in @admin
    patch skills_user_path(@employee), params: { post: "admin", category_id: @category.id }
    assert_response :unprocessable_entity
    patch skills_user_path(@employee), params: { post: "valo", category_id: mixed_category.id }
    assert_response :unprocessable_entity
    assert_empty @employee.skills
  end

  test "seul un admin nomme un chargé qualité ou un admin" do
    sign_in @manager
    patch toggle_quality_manager_user_path(@employee)
    assert_not @employee.reload.quality_manager?
    patch toggle_admin_user_path(@employee)
    assert_not @employee.reload.admin?

    sign_in @admin
    patch toggle_quality_manager_user_path(@employee)
    assert @employee.reload.quality_manager?
  end

  test "le chargé qualité désactive et réactive un compte" do
    sign_in @manager
    patch disable_user_path(@employee)
    assert @employee.reload.disabled?
    patch enable_user_path(@employee)
    assert_not @employee.reload.disabled?
  end
end
