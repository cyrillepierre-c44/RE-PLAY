ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # ── Petites factories maison (pas de FactoryBot) ────────────────────────

    # `post` : le poste tenu (les droits en dépendent). Par défaut un admin est à son poste
    # ADMIN, les autres à la VALO.
    def create_user(email: "user-#{SecureRandom.hex(4)}@example.com", admin: false, disabled: false, post: nil)
      user = User.create!(email: email, password: "motdepasse", admin: admin, disabled: disabled)
      user.current_post = post || (admin ? "admin" : "valo")
      user
    end

    # Coche dans la matrice de `user` les postes donnés pour toutes les catégories du moment.
    def grant_posts(user, *posts)
      Skill.categories.product(posts.flatten).each do |category, post|
        next unless Skill.offered?(category, post)

        user.skills.find_or_create_by!(category: category, post: post)
      end
      user
    end

    def default_category
      @default_category ||= Category.find_or_create_by!(name: "Peluches")
    end

    def mixed_category
      @mixed_category ||= Category.find_or_create_by!(name: "Grosses pièces") { |c| c.mixed = true }
    end

    def create_box(category: default_category, status: "pending")
      Box.create!(category: category, status: status)
    end

    def create_toy(box: nil, category: nil, **attrs)
      box ||= create_box
      Toy.create!(box: box, category: category || box.category, **attrs)
    end

    # Photo à joindre au formulaire du jouet (obligatoire pour l'enregistrer).
    def photo_upload
      Rack::Test::UploadedFile.new(StringIO.new("fake"), "image/jpeg", original_filename: "jouet.jpg")
    end

    # Enregistre une Action, ce qui fait de `user` un « toucheur » du record
    # (c'est le critère utilisé par les policies Toy/Box).
    def touch(record, user, content: "a créé")
      Action.create!(user: user, actionable: record, content: content)
    end
  end
end

module ActionDispatch
  class IntegrationTest
    include Devise::Test::IntegrationHelpers

    # Une personne qui a des postes passe par la fenêtre de choix avant tout écran : dans
    # les tests, elle a déjà choisi (le premier de ses postes).
    # Sans précision, la personne tient le poste donné à `create_user` ; un opérateur sans
    # matrice reçoit TRI et VALO pour toutes les catégories du moment.
    def sign_in(user, post: nil, **)
      super(user, **)
      post ||= user.current_post || user.login_posts.first
      unless user.admin? || user.quality_manager? || user.skills.exists?
        default_category
        grant_posts(user, "tri", "valo")
      end
      WorkSession.start!(user, post) if user.login_posts.include?(post)
    end
  end
end
