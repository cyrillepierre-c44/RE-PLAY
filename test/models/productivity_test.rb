require "test_helper"

class ProductivityTest < ActiveSupport::TestCase
  setup do
    @alice = create_user(email: "alice@example.com")
    @bob = create_user(email: "bob@example.com")
    @books = Category.create!(name: "Livres 0 - 6 ans", gamme_minutes: 15)
    @games = Category.create!(name: "Jeux de société 7 à 11 ans", gamme_minutes: 50)
    @day = Time.zone.local(2026, 12, 15) # un mardi
    @range = @day.beginning_of_day..@day.end_of_day
  end

  # Un jouet sorti de la caisse par `user` à l'heure dite, avec la ligne du journal qui va avec.
  def out(user, hour, min = 0, category: @books, **attrs)
    toy = create_toy(category: category, operator: user, created_at: @day.change(hour: hour, min: min), **attrs)
    Action.create!(user: user, actionable: toy, content: "a débuté la création", created_at: toy.created_at)
    toy
  end

  test "saturation : temps de gamme produit sur temps payé, pause retirée, depuis l'heure de début" do
    # Alice arrive tard (10h) : sa matinée compte quand même depuis 8h30 → 255 min − 15 de pause = 240.
    4.times { |i| out(@alice, 10, i * 10) }               # 4 livres = 60 min
    out(@alice, 11, category: @games)                      # 1 jeu de société = 50 min
    out(@alice, 11, 30, discard_causes: %w[sale], status: "suppr") # jeté à la sortie = 5 min

    row = Productivity.new(@range).rows.sole
    assert_equal ["alice", 115, 240, 48, -32], row.values_at(:name, :produced, :paid, :saturation, :gap_target)
    assert_equal [5, 0, 1, 1], row.values_at(:toys, :reworks, :discarded, :days)
  end

  test "temps payé : un enregistrement entre la fin et la déconnexion prolonge la demi-journée, pas au-delà" do
    out(@alice, 12, 55)   # 10 min après 12h45 → 250
    out(@alice, 16, 59)   # après-midi : 195 − 15 + 14 → 194
    out(@bob, 9)               # matinée simple → 240
    paid = Productivity.new(@range).rows.to_h { |row| [row[:name], row[:paid]] }
    assert_equal({ "alice" => 444, "bob" => 240 }, paid)
  end

  test "reprise d'un jouet refusé : la moitié du temps de gamme, à la personne qui a le jouet en charge" do
    toy = out(@alice, 9, category: @games)
    admin = create_user(admin: true)
    QualityCheck.create!(toy: toy, operator: @alice, checker: admin, round: 1, decision: "refused", causes: %w[completude],
                         cq_comment: "Il manque la règle", created_at: @day.change(hour: 10), reworked_at: @day.change(hour: 14))
    row = Productivity.new(@range).rows.sole
    assert_equal [75, 1], row.values_at(:produced, :reworks) # 50 + 25
    assert_equal 420, row[:paid]                              # matin 240 + après-midi 180
  end

  test "atelier, écart à l'atelier et catégorie sans temps de gamme" do
    16.times { |i| out(@alice, 9, i * 3) }                 # 240 min sur 240 → 100 %
    out(@bob, 9, category: @games)                          # 50 sur 240 → 21 %
    out(@bob, 9, 30, category: Category.create!(name: "Sans temps")) # compte zéro
    pr = Productivity.new(@range)
    assert_equal [%w[alice bob], [100, 21]], [pr.rows.map { |r| r[:name] }, pr.rows.map { |r| r[:saturation] }]
    assert_equal 60, pr.workshop[:saturation] # 290 sur 480
    assert_equal [40, -39], pr.rows.map { |r| r[:gap_workshop] }
    assert_equal ["Sans temps"], pr.missing
  end

  test "graphique d'une personne : un bâton par jour découpé par famille, et la famille dominante" do
    4.times { |i| out(@alice, 9, i * 10) }
    out(@alice, 11, category: @games)
    person = Productivity.new(@range).person(@alice.id)
    day = person[:days].sole
    assert_equal({ "livres" => 60.0, "societe" => 50.0 }, day[:segments])
    assert_equal [46, "livres", 100], [day[:saturation], day[:dominant], person[:scale]]
    assert_equal ["Livres", "Jeux de société"], person[:series].map(&:label)
    assert_equal [["Livres", 1, 46, 46, 0]], person[:families].map { |f| f.values_at(:label, :days, :saturation, :workshop, :gap) }
  end

  test "détail du calcul d'une personne : nombre × temps à l'unité par catégorie, reprises et jetés à part" do
    3.times { |i| out(@alice, 9, i * 10) }
    out(@alice, 10, category: @games)
    out(@alice, 11, discard_causes: %w[trop_abime], status: "suppr")
    reworked = create_toy(category: @games, operator: @alice, created_at: @day - 3.days)
    QualityCheck.create!(toy: reworked, round: 1, decision: "refused", causes: %w[nettoyage], cq_comment: "Sale",
                         operator: @alice, checker: @bob, created_at: @day - 2.days, reworked_at: @day.change(hour: 11, min: 30))
    person = Productivity.new(@range).person(@alice.id)
    setting = QualitySetting.current
    assert_equal [[:toys, "Jeux de société 7 à 11 ans", 1, 50.0, 50.0], [:toys, "Livres 0 - 6 ans", 3, 15.0, 45.0],
                  [:reworks, "Jeux de société 7 à 11 ans", 1, 50.0 * setting.rework_percent / 100, 50.0 * setting.rework_percent / 100],
                  [:discarded, "Jetés à la sortie de la caisse", 1, setting.discard_minutes.to_f, setting.discard_minutes.to_f]],
                 person[:lines].map { |line| line.values_at(:kind, :label, :count, :unit, :minutes) }
    assert_equal person[:total][:produced], person[:lines].sum { |line| line[:minutes] }.round, "la somme des lignes est le temps produit"
  end

  test "réglages : horaires au format 08:30, dans l'ordre" do
    setting = QualitySetting.current
    assert_equal %w[08:30 12:45 13:00 13:30 16:45 17:00], QualitySetting::TIMES.map { |name| setting.public_send("#{name}_time") }
    setting.am_start_time = "09:00"
    assert setting.valid?
    assert_equal 210, setting.half_day_minutes(:am) # 9h00 → 12h45 = 225 min, moins 15 de pause
    setting.am_end_time = "08:00"
    assert_not setting.valid?
  end

  # ── Postes (lot 4) ──────────────────────────────────────────────────────
  def at_post(user, post, from, to)
    hour = ->(value) { @day.change(hour: value.to_i, min: ((value % 1) * 60).round) }
    WorkSession.create!(user: user, post: post, started_at: hour.call(from), ended_at: hour.call(to))
  end

  test "postes : la demi-journée payée se partage entre les postes, seule la part VALO va à la saturation" do
    # Alice arrive à 9h : 2 h au TRI puis 1 h à la VALO → un tiers des 240 min de la matinée.
    at_post(@alice, "tri", 9, 11)
    at_post(@alice, "valo", 11, 12)
    4.times { |i| out(@alice, 11, i * 10) } # 4 livres = 60 min
    box = create_box
    box.update!(nb_toys: 12, created_at: @day.change(hour: 9, min: 30))
    Action.create!(user: @alice, actionable: box, content: "a créé", created_at: box.created_at)

    pr = Productivity.new(@range)
    assert_equal [60, 80, 75], pr.rows.sole.values_at(:produced, :paid, :saturation)
    tri = pr.post_rows.fetch("tri")
    assert_equal ["alice", 160, 1, 12], tri[:rows].sole.values_at(:name, :minutes, :count, :extra)
    assert_in_delta 0.4, tri[:rows].sole[:per_hour] # 1 caisse en 2 h 40
    assert_equal %w[tri], pr.post_rows.keys
    assert_equal 1, pr.person_posts(@alice.id).fetch("tri")[:count]
  end

  test "postes : une demi-journée au poste compte sans action, une demi-journée sans poste ne compte pas" do
    at_post(@alice, "valo", 9, 12) # matin à la VALO, rien d'enregistré
    out(@alice, 15) # après-midi : un jouet, mais aucun poste choisi
    row = Productivity.new(@range).rows.sole
    assert_equal [15, 240], row.values_at(:produced, :paid)

    out(@bob, 9) # Bob n'a aucune session ce jour-là : ancienne règle, matinée entière
    assert_equal 240, Productivity.new(@range).rows.find { |r| r[:name] == "bob" }[:paid]
  end

  test "postes : contrôle qualité et PRIX comptés par heure, une journée au TRI n'entre pas dans la saturation" do
    at_post(@bob, "cq", 8.5, 10.5)
    at_post(@bob, "prix", 10.5, 12.5)
    toys = Array.new(3) { out(@alice, 9) }
    toys.each_with_index do |toy, i|
      QualityCheck.create!(toy: toy, checker: @bob, operator: @alice, round: 1, decision: i.zero? ? "refused" : "accepted",
                           causes: i.zero? ? %w[nettoyage] : [], cq_comment: "vu", created_at: @day.change(hour: 10))
    end
    toys.last.update!(priced_at: @day.change(hour: 11), priced_by: @bob, real_price: 4)
    QualityCheck.create!(toy: toys.second, checker: @bob, operator: @alice, round: 2, decision: "refused", stage: "prix",
                         causes: %w[nettoyage], cq_comment: "vu", created_at: @day.change(hour: 11, min: 30))

    pr = Productivity.new(@range)
    assert_equal ["alice"], pr.rows.pluck(:name) # Bob n'a rien valorisé : pas de ligne de saturation
    assert_equal [120, 3, 1, 1.5], pr.post_rows.dig("cq", :rows).sole.values_at(:minutes, :count, :extra, :per_hour)
    assert_equal [120, 2, 1, 1.0], pr.post_rows.dig("prix", :rows).sole.values_at(:minutes, :count, :extra, :per_hour)

    # Un contrôle fait par quelqu'un sans temps connu au poste : compté, mais hors du « par heure » de l'ensemble.
    QualityCheck.create!(toy: toys.first, checker: @alice, operator: @bob, round: 2, decision: "accepted",
                         cq_comment: "vu", created_at: @day.change(hour: 15))
    total = Productivity.new(@range).post_rows.dig("cq", :total)
    assert_equal [120, 4, 1.5], total.values_at(:minutes, :count, :per_hour)
    assert_empty pr.person(@bob.id)[:days]
  end
end
