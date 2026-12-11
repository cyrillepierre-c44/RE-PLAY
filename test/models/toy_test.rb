require "test_helper"

class ToyTest < ActiveSupport::TestCase
  test "prend le statut pending par défaut" do
    assert_equal "pending", Toy.new.status
    assert_equal "pending", create_toy.status
  end

  test "refuse un statut hors enum" do
    assert_raises(ArgumentError) { create_toy(status: "n_importe_quoi") }
  end

  test "exige une caisse et une catégorie" do
    toy = Toy.new
    assert_not toy.valid?
    assert_includes toy.errors.attribute_names, :box
    assert_includes toy.errors.attribute_names, :category
  end

  test "refuse la catégorie Grosses pièces, réservée aux caisses" do
    toy = Toy.new(box: create_box, category: mixed_category)
    assert_not toy.valid?
    assert_includes toy.errors.attribute_names, :category
  end

  test "purge des brouillons : au bout de 3 jours ouvrés, jouets et caisses" do
    paris = Time.find_zone("Europe/Paris")
    travel_to paris.parse("2026-12-10 04:00") do # jeudi, heure de la purge
      box = create_box
      monday_toy  = create_toy(box: box, status: "draft", created_at: paris.parse("2026-12-07 17:30"))
      tuesday_toy = create_toy(box: box, status: "draft", created_at: paris.parse("2026-12-08 09:00"))
      old_real    = create_toy(box: box, created_at: paris.parse("2026-12-01 09:00"))
      monday_box  = Box.create!(category: default_category, status: "draft", created_at: paris.parse("2026-12-07 09:00"))
      touch(monday_toy, create_user)

      assert_difference("Action.count", -1) { PurgeDraftsJob.perform_now }

      assert_not Toy.exists?(monday_toy.id)
      assert_not Box.exists?(monday_box.id)
      assert Toy.exists?(tuesday_toy.id), "mardi → jeudi : 2 jours ouvrés seulement"
      assert Toy.exists?(old_real.id)
    end
  end

  test "purge des brouillons : le week-end ne compte pas" do
    paris = Time.find_zone("Europe/Paris")
    friday_toy = create_toy(status: "draft", created_at: paris.parse("2026-12-11 16:00"))
    travel_to(paris.parse("2026-12-15 04:00")) { assert_equal 0, Toy.purge_stale_drafts! } # mardi : 2 jours ouvrés
    travel_to(paris.parse("2026-12-16 04:00")) { assert_equal 1, Toy.purge_stale_drafts! } # mercredi : 3
    assert_not Toy.exists?(friday_toy.id)
    # lundi : tout ce qui date d'avant lundi a 1 jour ouvré ; dimanche : tout ce qui date d'avant vendredi
    assert_equal paris.parse("2026-12-14 00:00"), WorkingDays.cutoff(1, paris.parse("2026-12-14 08:00"))
    assert_equal paris.parse("2026-12-11 00:00"), WorkingDays.cutoff(1, paris.parse("2026-12-13 08:00"))
  end

  test "discard_draft! refuse un jouet qui n'est pas un brouillon" do
    assert_raises(ArgumentError) { create_toy.discard_draft! }
  end

  test "scope waiting couvre pending et review, validated couvre market, deleted couvre suppr" do
    pending_toy = create_toy
    review_toy  = create_toy(status: "review")
    market_toy  = create_toy(status: "market")
    suppr_toy   = create_toy(status: "suppr")

    assert_equal [ pending_toy.id, review_toy.id ].sort, Toy.waiting.ids.sort
    assert_equal [ market_toy.id ], Toy.validated.ids
    assert_equal [ suppr_toy.id ], Toy.deleted.ids
  end

  test "scopes sold et available se partagent les jouets" do
    sold_toy      = create_toy(sold: true)
    available_toy = create_toy

    assert_equal [ sold_toy.id ], Toy.sold.ids
    assert_includes Toy.available.ids, available_toy.id
    assert_not_includes Toy.available.ids, sold_toy.id
  end
end
