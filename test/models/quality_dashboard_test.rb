require "test_helper"

class QualityDashboardTest < ActiveSupport::TestCase
  setup do
    @admin = create_user(admin: true)
    @alice = create_user(email: "alice@example.com")
    @bob = create_user(email: "bob@example.com")
    @range = 1.day.ago..1.day.from_now
  end

  def check(operator, decision, causes: [], comment: nil)
    toy = create_toy(operator: operator, real_price: 5)
    control = QualityControl.new(toy, checker: @admin)
    assert control.decide(outcome: decision, causes: causes, comment: comment, nc_slot: 1), toy.errors.full_messages.to_sentence
    toy
  end

  test "bon du 1er coup VALO, causes et lignes par opérateur" do
    3.times { check(@alice, "market") }
    check(@alice, "review", causes: %w[nettoyage completude], comment: "Sale et incomplet")
    check(@bob, "review", causes: %w[completude], comment: "Incomplet")
    check(@bob, "suppr", causes: %w[abime], comment: "Trop usé") # ni bon ni non conforme : ses causes ne comptent pas

    q = QualityDashboard.new(@range)
    assert_equal [5, 3, 60, 40], [q.valo_total, q.valo_ok, q.fpy_valo, q.nc_rate]
    assert_equal 3, q.problems_count
    assert_equal %w[completude nettoyage], q.cause_rows.map { |row| row[:cause].key }
    assert_equal [2, 1], q.cause_rows.map { |row| row[:count] }
    assert_equal [67, 100], q.cause_rows.map { |row| row[:cumulative] }

    alice, bob = q.operator_rows
    assert_equal [@alice, 4, 75, 2, 1], [alice[:user], alice[:total], alice[:fpy], alice[:problems], alice[:open]]
    assert_equal [@bob, 1, 0, 1], [bob[:user], bob[:total], bob[:fpy], bob[:problems]]
    assert_equal 2, q.open_checks.size

    title, rows = q.detail(cause: "completude", operator_id: @bob.id)
    assert_match(/Complétude · bob/, title)
    assert_equal ["Incomplet"], rows.map(&:cq_comment)
  end

  test "clic sur une personne : ses refus de la période et ce qu'elle a à reprendre, même refusé avant" do
    old = check(@alice, "review", causes: %w[photo], comment: "Ancien refus")
    old.quality_checks.sole.update_columns(created_at: 10.days.ago)
    check(@alice, "review", causes: %w[nettoyage], comment: "Refus du jour")
    check(@bob, "review", causes: %w[nettoyage], comment: "Refus de Bob")

    title, rows = QualityDashboard.new(@range).detail(operator_id: @alice.id)
    assert_match(/alice · refus de la période et non-conformités à reprendre/, title)
    assert_equal ["Refus du jour", "Ancien refus"], rows.map(&:cq_comment)

    # un jour sans refus pour elle : la liste montre quand même ce qui reste à reprendre
    _, rows = QualityDashboard.new(3.days.ago..2.days.ago).detail(operator_id: @alice.id)
    assert_equal ["Refus du jour", "Ancien refus"], rows.map(&:cq_comment)
    # avec une cause, la liste reste celle des refus de la période
    _, rows = QualityDashboard.new(3.days.ago..2.days.ago).detail(operator_id: @alice.id, cause: "photo")
    assert_empty rows
  end

  test "non-conformités ouvertes et en retard, délai de retraitement" do
    toy = check(@alice, "review", causes: %w[photo], comment: "Floue")
    monday = Time.find_zone("Europe/Paris").parse("2026-11-09 10:00")
    refusal = toy.quality_checks.sole
    refusal.update_columns(created_at: monday)

    travel_to monday + 8.days do
      q = QualityDashboard.new(monday - 1.day..monday + 9.days)
      assert_equal [1, 1, 6], [q.open_checks.size, q.late_checks.size, q.oldest_open_days]
      refusal.update!(reworked_at: monday + 2.days)
      toy.update_columns(status: "pending")
      q = QualityDashboard.new(monday - 1.day..monday + 9.days)
      assert_equal [0, 2.0], [q.open_checks.size, q.rework_delay]
    end
  end

  test "jouets valorisés par personne : des jouets, pas des actions ; écartés et brouillons à part" do
    box = create_box
    5.times { |i| create_toy(box: box, operator: @alice).tap { |toy| 3.times { touch(toy, @alice, content: "a modifié le jouet J#{toy.id} (#{i})") } } }
    create_toy(box: box, operator: @alice, status: "suppr", discard_causes: %w[incomplet])
    create_toy(box: box, operator: @alice, status: "draft") # brouillon : ignoré
    2.times { create_toy(box: box, operator: @bob) }
    old = create_toy(box: box, operator: @bob, status: "suppr") # écarté avant le 16/11/2026 : seul le journal le dit
    touch(old, @bob, content: "bob@example.com a jeté directement le jouet J#{old.id}")
    create_toy(box: box, operator: @bob).update_columns(created_at: 1.month.ago) # hors période

    q = QualityDashboard.new(@range)
    assert_equal [[@alice, 5, 1, 6], [@bob, 2, 1, 3]], q.activity_rows.map { |row| row.values_at(:user, :valued, :discarded, :total) }
    assert_equal({ valued: 7, discarded: 2, total: 9 }, q.activity_total)
  end

  test "bon du 1er coup TRI : seules les causes du TRI comptent, par créateur de caisse" do
    box = create_box
    touch(box, @alice) # alice a créé (trié) la caisse
    3.times { create_toy(box: box, operator: @bob) }
    create_toy(box: box, operator: @bob, status: "suppr", discard_causes: %w[sans_ce])
    create_toy(box: box, operator: @bob, status: "suppr", discard_causes: %w[incomplet]) # pas la faute du TRI
    create_toy(box: box, status: "draft") # brouillon : ignoré

    q = QualityDashboard.new(@range)
    assert_equal [5, 1, 1, 80], [q.toys_out.size, q.tri_rejects.size, q.valo_rejects.size, q.fpy_tri]
    row = q.sorter_rows.sole
    assert_equal [@alice, 5, 1, 80], [row[:user], row[:total], row[:rejected], row[:fpy]]
    _title, toys = q.detail(scope: "tri", sorter_id: @alice.id)
    assert_equal [%w[sans_ce]], toys.map(&:discard_causes)
  end

  test "un refus sans cause (historique) compte comme un problème non renseigné" do
    toy = create_toy(operator: @alice)
    QualityCheck.new(toy: toy, round: 1, decision: "refused", causes: [], operator: @alice, checker: @admin).save!(validate: false)

    q = QualityDashboard.new(@range)
    assert_equal 1, q.problems_count
    assert_equal ["inconnue"], q.cause_rows.map { |row| row[:cause].key }
    row = q.operator_rows.sole
    assert_equal [1, 1, { "inconnue" => 1 }], [row[:refused], row[:problems], row[:causes]]
    title, rows = q.detail(cause: "inconnue")
    assert_match(/non renseignée/, title)
    assert_equal [toy.id], rows.map(&:toy_id)
  end

  test "seuil de fiabilité : pas de pourcentage sous min_sample, vue du jour sur une journée" do
    3.times { check(@alice, "market") }
    refused = check(@alice, "review", causes: %w[photo], comment: "Floue")
    refused.quality_checks.sole.update!(reworked_at: Time.current)

    q = QualityDashboard.new(@range)
    row = q.operator_rows.sole
    assert_not q.reliable?(q.valo_total)
    assert_equal [false, 3, 4, 1], [row[:reliable], row[:ok], row[:total], row[:reworked]]
    assert q.weekly.all? { |week| week[:fpy].nil? }, "pas de point sur la courbe sous le seuil"
    assert_not q.daily?
    assert QualityDashboard.new(Time.current.beginning_of_day..Time.current.end_of_day).daily?

    QualitySetting.current.update!(min_sample: 4)
    q = QualityDashboard.new(@range)
    assert q.reliable?(q.valo_total)
    assert q.operator_rows.sole[:reliable]
    assert q.weekly.all? { |week| week[:fpy].nil? }, "la semaine en cours n'est pas sur la courbe"
  end

  test "la courbe s'arrête à la dernière semaine complète" do
    QualitySetting.current.update!(min_sample: 1)
    monday = Time.find_zone("Europe/Paris").parse("2026-11-16 09:00")
    toy = check(@alice, "market")
    toy.quality_checks.sole.update_columns(created_at: monday - 3.days) # vendredi de la semaine 46

    travel_to monday + 1.day do # mardi de la semaine 47
      weeks = QualityDashboard.new(monday - 30.days..monday + 2.days).weekly
      assert_equal "S46", weeks.last[:label]
      assert_equal 100, weeks.last[:fpy]
    end
  end

  test "tableau opérateurs × causes : en taux pour 100 jouets, pas en nombre brut" do
    QualitySetting.current.update!(min_sample: 5)
    18.times { check(@alice, "market") }
    2.times { check(@alice, "review", causes: %w[completude], comment: "Incomplet") } # 2 problèmes sur 20 = 10 %
    3.times { check(@bob, "market") }
    2.times { check(@bob, "review", causes: %w[completude], comment: "Incomplet") }   # 2 problèmes sur 5 = 40 %
    carl = create_user(email: "carl@example.com")
    check(carl, "review", causes: %w[completude], comment: "Incomplet")               # 1 jouet : sous le seuil

    rows = QualityDashboard.new(@range).matrix_rows
    assert_equal %w[bob alice carl], rows.map { |row| row[:user].email.split("@").first }, "le plus fort taux d'abord, pas le plus gros volume"
    assert_equal [40.0, 10.0, nil], rows.map { |row| row[:rates]["completude"] }
    assert_equal [40.0, 10.0, nil], rows.map { |row| row[:problem_rate] }
    assert_equal 40.0, QualityDashboard.new(@range).matrix_max_rate
  end

  test "graphiques par catégorie : barres découpées par cause, de la catégorie la plus chargée à la moins chargée" do
    puzzles = Category.create!(name: "Puzzles")
    livres = Category.create!(name: "Livres")
    in_category = lambda do |category, operator, decision, causes = []|
      toy = check(operator, decision, causes: causes, comment: ("Refus" if decision == "review"))
      toy.update_columns(category_id: category.id)
    end
    in_category.(puzzles, @alice, "review", %w[completude nettoyage])
    in_category.(puzzles, @bob, "review", %w[completude])
    in_category.(puzzles, @alice, "market")
    in_category.(livres, @alice, "review", %w[langue]) # 9e cause du catalogue : regroupée dans « Autres causes »
    3.times { in_category.(livres, @bob, "market") }

    chart = QualityDashboard.new(@range).category_chart("valo")
    assert_equal %w[Puzzles Livres], chart[:rows].map { |row| row[:name] }
    top = chart[:rows].first
    assert_equal [3, 2, 3], [top[:total], top[:toys], top[:base]] # 3 problèmes, 2 jouets refusés sur 3 contrôlés
    assert_equal({ "completude" => 2, "nettoyage" => 1 }, top[:segments])
    assert_equal({ "other" => 1 }, chart[:rows].last[:segments])
    assert_equal [["completude", 1], ["nettoyage", 3], ["other", "other"]], chart[:series].map { |serie| [serie.key, serie.slot] }
    assert_nil top[:rate] # moins de min_sample jouets : pas de pourcentage

    QualitySetting.current.update!(min_sample: 3)
    assert_equal 67, QualityDashboard.new(@range).category_chart("valo")[:rows].first[:rate]

    activity = QualityDashboard.new(@range).category_chart("activity", operator_id: @bob.id)
    assert_match(/bob/, activity[:title])
    assert_equal [["Livres", 3], ["Puzzles", 1]], activity[:rows].map { |row| [row[:name], row[:total]] }
    assert_equal 1, activity[:series].size
  end

  test "jouets jetés : à la sortie de la caisse d'un côté, après valorisation de l'autre" do
    box = create_box
    2.times { create_toy(box: box, operator: @alice, status: "suppr", discard_causes: %w[trop_abime]) }
    create_toy(box: box, operator: @alice, status: "vrac", discard_causes: %w[incomplet])
    create_toy(box: box, operator: @alice, status: "pending", discard_causes: %w[sale]) # remis en valorisation : plus compté
    rebut = check(@bob, "suppr", causes: %w[abime], comment: "Trop usé")
    trashed = create_toy(box: box, operator: @bob, status: "suppr") # valorisé puis mis à la corbeille par un admin
    touch(trashed, @admin, content: "admin@example.com a supprimé le jouet J#{trashed.id}")
    check(@bob, "market") # vendu : pas compté

    q = QualityDashboard.new(@range)
    assert_equal [3, 2, 5, 40], [q.lost_before.size, q.lost_after.size, q.lost_total, q.lost_after_share]
    assert_equal [trashed.id, rebut.id].sort, q.lost_after.map { |row| row[:toy].id }.sort
    assert_equal ["Contrôle qualité, 1er tour", "Corbeille"], q.lost_after.map { |row| row[:how] }.sort
    assert_equal "2 au rebut, 1 au vrac", q.lost_destinations(q.lost_before.map { |toy| toy[:status] })

    title, rows = q.detail(scope: "lost_after")
    assert_match(/après valorisation/, title)
    assert_equal 2, rows.size
    _, before = q.detail(scope: "tri", lost: "1")
    assert_equal 3, before.size
    # Les deux cartes disent le même nombre : le jouet jeté puis remis en valorisation ne compte nulle part.
    assert_equal q.lost_before.size, q.tri_rejects.size + q.valo_rejects.size
    assert_equal q.lost_before.sum { |toy| toy[:causes].size }, q.discard_rows.sum { |row| row[:count] }

    # Les mêmes jouets en graphiques : par catégorie, par personne qui jette, par responsable de la caisse.
    carol = create_user(email: "carol@example.com")
    touch(box, carol, content: "a créé la caisse") # carol a rempli la caisse : c'est elle le TRI
    group = QualityDashboard.new(@range).chart_group("lost_before")
    assert_equal ["Par catégorie", "Par personne qui jette", "Par responsable de la caisse (TRI)"], group[:charts].map { |c| c[:title] }
    assert_equal({ scope: "tri", lost: 1 }, group[:list])
    by_discarder, by_sorter = group[:charts][1], group[:charts][2]
    assert_equal [["alice", 3, 4]], by_discarder[:rows].map { |row| row.values_at(:name, :toys, :base) } # 3 jetés sur 4 sortis par elle
    assert_equal({ "trop_abime" => 2, "incomplet" => 1 }, by_discarder[:rows].first[:segments])
    assert_equal ["Incomplet", "Trop abîmé · TRI"], by_discarder[:series].map(&:label)
    assert_equal [["carol", 3, 5]], by_sorter[:rows].map { |row| row.values_at(:name, :toys, :base) } # 5 jouets sortis de sa caisse

    after = QualityDashboard.new(@range).chart_group("lost_after")
    assert_equal ["Par valoriste", "Par personne qui a jeté", "Par responsable de la caisse (TRI)"], after[:charts].map { |c| c[:title] }
    assert_equal [["bob", 2]], after[:charts][0][:rows].map { |row| row.values_at(:name, :total) }
    assert_equal [[@admin.email.split("@").first, 2]], after[:charts][1][:rows].map { |row| row.values_at(:name, :total) }
    assert_equal({ "Contrôle qualité, 1er tour" => 1, "Corbeille" => 1 }, after[:charts][1][:rows].first[:segments])
  end

  test "sans données, rien ne casse" do
    q = QualityDashboard.new(@range)
    assert_nil q.fpy_valo
    assert_nil q.fpy_tri
    assert_empty q.cause_rows
    assert_empty q.operator_rows
    assert_equal QualityDashboard::WEEKS, q.weekly.size
  end

  test "TRI : non mesuré avant le 07/12/2026, compté seulement depuis cette date sur une période à cheval" do
    since = QualityDashboard::TRI_MEASURED_SINCE
    box = create_box
    3.times { create_toy(box: box, operator: @alice, created_at: since - 3.days) }

    before = QualityDashboard.new((since - 7.days)..(since - 1.second))
    assert_not before.tri_measured?
    assert_nil before.fpy_tri, "jamais 100 % par défaut : les raisons d'écarter n'étaient pas enregistrées"
    assert_empty before.sorter_rows
    assert_equal 3, before.activity_total[:total], "l'activité par personne, elle, reste comptée"

    create_toy(box: box, operator: @alice, created_at: since + 1.hour)
    create_toy(box: box, operator: @alice, status: "suppr", discard_causes: %w[dangereux], created_at: since + 2.hours)
    straddling = QualityDashboard.new((since - 7.days)..(since + 1.day))
    assert straddling.tri_partial?
    assert_equal [2, 50], [straddling.tri_toys.size, straddling.fpy_tri]
    assert_equal 5, straddling.toys_out.size

    after = QualityDashboard.new(since..(since + 1.day))
    assert_not after.tri_partial?
    assert_not after.reconstructed?
    assert_equal 50, after.fpy_tri
  end
end
