# Chiffres du volet qualité du tableau de bord (page /dashboard), pour une
# période donnée. Définitions arrêtées avec Enjoué le 16/11/2026 :
#
# - Bon du 1er coup VALO = jouets mis en vente dès le 1er contrôle ÷ jouets
#   passés au 1er contrôle sur la période (les envois directs au vrac, au don ou
#   au rebut ne sont comptés ni en bon ni en non conforme).
# - Bon du 1er coup TRI = jouets sortis des caisses qui n'ont PAS été jetés à
#   l'entrée pour une cause que le TRI devait écarter (QualityCause::TRI_KEYS)
#   ÷ jouets sortis des caisses. Le TRI d'une caisse = la personne qui l'a créée.
# - Un jouet est rangé dans la période où il a été CONTRÔLÉ, pas valorisé : sur une
#   journée, le taux d'un opérateur ne dit rien de son travail du jour, et un
#   échantillon de 10 jouets bascule de 10 points à chaque refus. D'où le seuil
#   `min_sample` (réglable) sous lequel aucun pourcentage n'est affiché, et la
#   vue du jour (`daily?`) qui suit le stock : NC ouvertes, reçues, retraitées.
# - Le TRI n'est mesuré que depuis le 07/12/2026 (TRI_MEASURED_SINCE) : avant, les raisons
#   d'écarter un jouet n'étaient pas enregistrées, et le calcul donnait 100 % à tort. Une
#   période entièrement antérieure affiche « non mesuré » ; une période à cheval ne compte
#   que les jouets sortis depuis cette date (`tri_toys`). Avant cette date aussi, les
#   contrôles VALO sont reconstitués depuis l'ancien journal (`quality:backfill`) : approximatifs.
# - Délais en jours ouvrés (WorkingDays).
# - « En ce moment » ne dépend pas de la période : c'est l'état de l'atelier.
class QualityDashboard
  TOP_CAUSES = 5
  TRI_MEASURED_SINCE = Time.find_zone(WorkingDays::ZONE).local(2026, 12, 7)
  WEEKS = 8
  # Graphiques par catégorie : nombre de couleurs que l'œil distingue dans une barre découpée.
  # Les causes suivantes du catalogue sont regroupées dans un segment gris.
  CHART_COLORS = 8
  Series = Struct.new(:key, :label, :slot)
  # Raisons d'écarter, dans l'ordre des couleurs du graphique : les plus fréquentes d'abord
  # (relevé du 21/12/2026), pour qu'elles aient chacune leur couleur ; les autres sont regroupées.
  DISCARD_CHART_ORDER = %w[incomplet trop_abime puzzle sale dangereux electronique en_panne hors_perimetre].freeze

  attr_reader :range, :setting

  def initialize(range)
    @range = range
    @setting = QualitySetting.current
  end

  # Assez de jouets pour qu'un pourcentage ait un sens ?
  def reliable?(total) = total.to_i >= setting.min_sample

  # Période d'une journée (Aujourd'hui, Hier, ou deux dates identiques).
  def daily? = (range.end - range.begin) <= 1.day

  # ── En ce moment ────────────────────────────────────────────────────────
  def open_checks
    # Même définition que la liste « À reprendre » : le dernier refus de chaque jouet « CQ refusé ».
    @open_checks ||= Toy.review.includes(:quality_checks).filter_map(&:open_check).sort_by(&:created_at)
  end

  def late_checks = open_checks.select { |check| check.late?(setting.red_after_days) }
  def oldest_open_days = open_checks.first&.working_days_open
  def arbitrage_count = Toy.arbitrage.count

  # ── VALO ────────────────────────────────────────────────────────────────
  def first_round = @first_round ||= QualityCheck.rated.where(round: 1, created_at: range).to_a
  def refusals = @refusals ||= QualityCheck.refused.where(created_at: range).to_a
  def valo_total = first_round.size
  def valo_ok = first_round.count(&:accepted?)
  def fpy_valo = rate(valo_ok, valo_total)
  def nc_rate = fpy_valo && (100 - fpy_valo)
  def problems_count = refusals.sum { |check| causes_of(check).size }

  # Causes d'un refus ; un refus sans cause (historique) vaut un problème « non renseigné ».
  def causes_of(check) = check.causes.presence || [QualityCause::UNKNOWN.key]

  def second_round = @second_round ||= QualityCheck.rated.where(round: 2, created_at: range).to_a
  def second_refusal_rate = rate(second_round.count(&:refused?), second_round.size)

  def rework_delay = average_days(refusals.select(&:reworked_at)) { |c| WorkingDays.elapsed(c.created_at, c.reworked_at) }
  def total_delay = average_days(refusals.select(&:resolved_at)) { |c| WorkingDays.elapsed(c.created_at, c.resolved_at) }

  # [{ cause:, count:, share: (largeur de barre), cumulative:, delay: }] du plus fréquent au plus rare
  def cause_rows
    @cause_rows ||= begin
      counts = refusals.flat_map { |check| causes_of(check) }.tally
      max = counts.values.max.to_f
      running = 0
      all_causes = QualityCause::CQ + [QualityCause::UNKNOWN]
      all_causes.select { |cause| counts[cause.key] }.sort_by { |cause| -counts[cause.key] }.map do |cause|
        running += counts[cause.key]
        reworked = refusals.select { |c| c.reworked_at && causes_of(c).include?(cause.key) }
        { cause: cause, count: counts[cause.key], share: (counts[cause.key] / max * 100).round,
          cumulative: rate(running, problems_count),
          delay: average_days(reworked) { |c| WorkingDays.elapsed(c.created_at, c.reworked_at) } }
      end
    end
  end

  # Bon du 1er coup des WEEKS dernières semaines COMPLÈTES (jusqu'à la fin de la
  # période). La semaine en cours n'y figure pas : son taux bouge d'heure en heure
  # en début de semaine, il ne se compare aux autres qu'une fois la semaine finie.
  def weekly
    @weekly ||= begin
      reference = [range.end, Time.current].min
      last_monday = reference.to_date.beginning_of_week(:monday)
      last_monday -= 1.week if (last_monday + 6).end_of_day > Time.current
      first_monday = last_monday - (WEEKS - 1).weeks
      checks = QualityCheck.rated.where(round: 1, created_at: first_monday.beginning_of_day..(last_monday + 6).end_of_day)
                           .pluck(:created_at, :decision)
      by_week = checks.group_by { |created_at, _| created_at.to_date.beginning_of_week(:monday) }
      (0...WEEKS).map do |i|
        monday = first_monday + i.weeks
        rows = by_week[monday] || []
        { monday: monday, label: "S#{monday.cweek}", total: rows.size,
          fpy: (rate(rows.count { |_, decision| decision == "accepted" }, rows.size) if reliable?(rows.size)) }
      end
    end
  end

  # Une ligne par valorisateur, du meilleur Bon du 1er coup au moins bon.
  def operator_rows
    @operator_rows ||= begin
      reworked = QualityCheck.refused.where(reworked_at: range).group(:operator_id).count
      ids = (first_round.map(&:operator_id) + refusals.map(&:operator_id) + open_checks.map(&:operator_id) + reworked.keys).uniq
      users = User.where(id: ids.compact).index_by(&:id)
      rows = ids.map do |id|
        firsts = first_round.select { |c| c.operator_id == id }
        mine = refusals.select { |c| c.operator_id == id }
        opened = open_checks.select { |c| c.operator_id == id }
        { user: users[id], id: id, total: firsts.size, ok: firsts.count(&:accepted?),
          controls: firsts.size + second_round.count { |c| c.operator_id == id },
          fpy: rate(firsts.count(&:accepted?), firsts.size), refused: mine.size,
          problems: mine.sum { |c| causes_of(c).size }, causes: mine.flat_map { |c| causes_of(c) }.tally,
          delay: average_days(mine.select(&:reworked_at)) { |c| WorkingDays.elapsed(c.created_at, c.reworked_at) },
          open: opened.size, late: opened.count { |c| c.late?(setting.red_after_days) },
          reworked: reworked[id].to_i, reliable: reliable?(firsts.size) }
      end
      # Vue du jour : ceux qui ont le plus de retard d'abord. Sinon : les taux fiables, du meilleur au moins bon.
      if daily?
        rows.sort_by { |row| [-row[:late], -row[:open], -row[:refused]] }
      else
        rows.sort_by { |row| [row[:reliable] ? 0 : 1, -(row[:fpy] || -1), -row[:total]] }
      end
    end
  end

  # Un retraitement a-t-il été enregistré sur la période ? Sinon les colonnes
  # « Retraités » et « Délai » n'ont rien à montrer (c'est le cas de tout
  # l'historique d'avant le suivi qualité, qui ne connaissait pas cette étape).
  def rework_recorded? = operator_rows.any? { |row| row[:reworked].positive? || row[:delay] }

  def matrix_causes = cause_rows.first(TOP_CAUSES).map { |row| row[:cause] }

  # Tableau opérateurs × causes, en problèmes pour 100 contrôles (1er et 2e tours,
  # puisque les problèmes des deux tours sont comptés) et non en nombre brut :
  # sinon celui qui traite le plus de jouets paraît le plus en difficulté. Les opérateurs sous le seuil de fiabilité gardent leurs nombres
  # bruts, sans couleur, en bas du tableau.
  def matrix_rows
    @matrix_rows ||= begin
      rows = operator_rows.select { |row| row[:problems].positive? }.map do |row|
        rates = row[:reliable] ? row[:causes].transform_values { |count| count * 100.0 / row[:controls] } : {}
        row.merge(rates: rates, problem_rate: (row[:problems] * 100.0 / row[:controls] if row[:reliable]))
      end
      rows.sort_by { |row| [row[:reliable] ? 0 : 1, -(row[:problem_rate] || 0), -row[:problems]] }
    end
  end

  def matrix_max_rate = matrix_rows.flat_map { |row| row[:rates].values_at(*matrix_causes.map(&:key)).compact }.max.to_f

  # ── TRI ─────────────────────────────────────────────────────────────────
  # Un jouet jeté à la sortie de la caisse puis remis en valorisation n'est plus un jouet jeté :
  # ses raisons d'écarter sont ignorées partout (TRI, raisons, jouets jetés, jouets valorisés).
  # Avant le 21/12/2026 la carte des raisons le comptait encore, la carte « Jouets jetés » non
  # (164 contre 163 en décembre, J10320).
  def toys_out
    @toys_out ||= Toy.not_draft.where(created_at: range)
                     .pluck(:id, :box_id, :status, :discard_causes, :operator_id, :created_at, :category_id)
                     .map do |id, box_id, status, causes, operator_id, created_at, category_id|
                       { id: id, box_id: box_id, status: status, causes: LOST_STATUSES.include?(status) ? causes : [],
                         operator_id: operator_id, created_at: created_at,
                         category_id: category_id }
                     end
  end

  # Le TRI est-il mesuré sur (au moins une partie de) la période ? Et sur une partie seulement ?
  def tri_measured? = range.end >= TRI_MEASURED_SINCE
  def tri_partial? = tri_measured? && range.begin < TRI_MEASURED_SINCE
  def reconstructed? = range.begin < TRI_MEASURED_SINCE
  def measured_since_label = TRI_MEASURED_SINCE.strftime("%d/%m/%Y")

  # Jouets sortis des caisses depuis que les raisons d'écarter sont enregistrées : la base du TRI.
  def tri_toys = @tri_toys ||= toys_out.select { |toy| toy[:created_at] >= TRI_MEASURED_SINCE }

  def tri_rejects = tri_toys.select { |toy| toy[:causes].intersect?(QualityCause::TRI_KEYS) }
  def valo_rejects = toys_out.select { |toy| toy[:causes].any? && !toy[:causes].intersect?(QualityCause::TRI_KEYS) }
  def fpy_tri = rate(tri_toys.size - tri_rejects.size, tri_toys.size)

  def discard_rows
    @discard_rows ||= begin
      counts = toys_out.flat_map { |toy| toy[:causes] }.tally
      max = counts.values.max.to_f
      QualityCause::DISCARD.select { |cause| counts[cause.key] }.sort_by { |cause| -counts[cause.key] }.map do |cause|
        { cause: cause, count: counts[cause.key], share: (counts[cause.key] / max * 100).round }
      end
    end
  end

  # Une ligne par responsable de caisse (créateur = auteur de la 1re action sur la caisse).
  def sorter_rows
    @sorter_rows ||= begin
      creators = box_creators(tri_toys.map { |toy| toy[:box_id] }.uniq)
      users = User.where(id: creators.values.uniq).index_by(&:id)
      rows = tri_toys.group_by { |toy| creators[toy[:box_id]] }.map do |user_id, toys|
        rejected = toys.count { |toy| toy[:causes].intersect?(QualityCause::TRI_KEYS) }
        { user: users[user_id], id: user_id, total: toys.size, rejected: rejected, fpy: rate(toys.size - rejected, toys.size),
          reliable: reliable?(toys.size) }
      end
      rows.sort_by { |row| [row[:reliable] ? 0 : 1, -(row[:fpy] || -1), -row[:total]] }
    end
  end

  # ── Activité ────────────────────────────────────────────────────────────
  # Une ligne par personne : les jouets qu'elle a sortis des caisses sur la
  # période (date de création de la fiche, brouillons exclus), séparés en
  # valorisés (fiche remplie) et écartés à l'entrée. On compte des JOUETS, pas
  # des lignes du journal : valoriser un jouet y écrit deux actions (« a débuté
  # la création » puis « a modifié »), et chaque correction en ajoute une.
  def activity_rows
    @activity_rows ||= begin
      users = User.where(id: toys_out.map { |toy| toy[:operator_id] }.uniq.compact).index_by(&:id)
      rows = toys_out.group_by { |toy| toy[:operator_id] }.map do |user_id, toys|
        discarded = toys.count { |toy| discarded_at_entry?(toy) }
        { user: users[user_id], id: user_id, valued: toys.size - discarded, discarded: discarded, total: toys.size }
      end
      rows.sort_by { |row| [-row[:valued], -row[:total]] }
    end
  end

  def activity_total = %i[valued discarded total].index_with { |key| activity_rows.sum { |row| row[key] } }

  # ── Jouets jetés : avant ou après la valorisation ─────────────────────────
  # (dans le code : « lost ». À l'écran on dit « jetés », jamais « perdus » : un jouet
  # jeté à la sortie de la caisse l'est comme il doit l'être — Cyrille, 21/12/2026.)
  # Deux familles, à ne pas additionner sans les distinguer :
  # - avant : jouet écarté à la sortie de la caisse (« jeter directement »), compté à
  #   la date où il sort de la caisse — il n'a presque rien coûté ;
  # - après : jouet valorisé puis jeté (rebut au contrôle qualité, à l'arbitrage, ou
  #   mis à la corbeille par un admin), compté à la date où il est jeté — le temps
  #   de valorisation est dépensé pour rien.
  # Rebut, vrac et don sont comptés ensemble. Un jouet remis en
  # valorisation depuis n'est plus compté. La proportion entre les deux familles dit
  # si l'on jette trop tôt (surqualité à l'entrée) ou trop tard (valorisation pour rien).
  LOST_STATUSES = %w[suppr vrac don].freeze
  LOST_LABELS = { "suppr" => "au rebut", "vrac" => "au vrac", "don" => "en don" }.freeze
  LOST_ROUNDS = { 1 => "Contrôle qualité, 1er tour", 2 => "Contrôle qualité, 2e tour",
                  QualityCheck::ARBITRATION_ROUND => "Arbitrage" }.freeze

  def lost_before
    @lost_before ||= toys_out.select { |toy| discarded_at_entry?(toy) && LOST_STATUSES.include?(toy[:status]) }
  end

  # [{ toy:, at:, how:, causes:, comment: }] du plus récent au plus ancien.
  def lost_after
    @lost_after ||= begin
      rows = {}
      QualityCheck.where(decision: %w[discarded vrac don], created_at: range).includes(toy: %i[operator category])
                  .order(:created_at).each do |check|
        toy = check.toy
        next unless LOST_STATUSES.include?(toy.status) && toy.discard_causes.empty?

        how = LOST_ROUNDS.fetch(check.round, "Contrôle qualité")
        rows[toy.id] = { toy: toy, at: check.created_at, how: how, causes: check.cause_labels, comment: check.cq_comment,
                         by_id: check.checker_id }
      end
      trashed_after_valo(rows.keys).each do |toy, (at, user_id)|
        rows[toy.id] = { toy: toy, at: at, how: "Corbeille", causes: [], comment: nil, by_id: user_id }
      end
      rows.values.sort_by { |row| row[:at] }.reverse
    end
  end

  def lost_total = lost_before.size + lost_after.size
  def lost_after_share = rate(lost_after.size, lost_total)

  # « 90 au rebut, 34 au vrac, 1 en don »
  def lost_destinations(statuses)
    counts = statuses.map(&:to_s).tally
    LOST_STATUSES.filter_map { |status| "#{counts[status]} #{LOST_LABELS[status]}" if counts[status] }.join(", ")
  end

  # ── Graphiques par catégorie ─────────────────────────────────────────────
  # Ouverts par un clic sur la zone rouge d'une carte (VALO, TRI) ou sur la barre
  # d'une personne. Une ligne par catégorie de jouet, de la plus chargée à la moins
  # chargée ; la barre est découpée par cause. Un jouet qui a deux causes compte
  # dans deux segments : la barre compte des problèmes, la colonne « jouets » des jouets.
  # Renvoie { title:, sub:, note:, unit:, series:, rows:, max:, base_label:, rate_label: }.
  def category_chart(kind, operator_id: nil)
    case kind.to_s
    when "tri" then tri_chart
    when "activity" then activity_chart(operator_id)
    else valo_chart
    end
  end

  # Plusieurs graphiques dans la même fenêtre : { title:, charts: [...], list: (paramètres de la liste des jouets) }.
  # Jouets jetés (clic sur une tuile de la carte « Jouets jetés ») : les mêmes jouets vus sous trois angles.
  # - à la sortie de la caisse : par catégorie, par personne qui jette, par responsable de la caisse.
  #   Deux lectures à ne pas confondre : beaucoup de jetés dans les caisses d'une personne → elle trie
  #   mal ; une personne qui jette beaucoup plus que les autres → elle jette trop, et ses jetés pèsent
  #   à tort sur ceux qui ont rempli les caisses.
  # - après valorisation : par valoriste, par personne qui a jeté (contrôleur), par responsable de la caisse.
  def chart_group(kind, operator_id: nil)
    case kind.to_s
    when "lost_before"
      { title: "Jouets jetés à la sortie de la caisse", charts: lost_before_charts, list: { scope: "tri", lost: 1 } }
    when "lost_after"
      { title: "Jouets jetés après valorisation", charts: lost_after_charts, list: { scope: "lost_after" } }
    else
      chart = category_chart(kind, operator_id: operator_id)
      { title: chart[:title], charts: [chart], list: nil }
    end
  end

  # ── Détail (clic sur une barre, un point, une case…) ─────────────────────
  # Renvoie [titre, contrôles] ou, pour le TRI, [titre, jouets].
  def detail(filter)
    case filter[:scope]
    when "open" then ["Non-conformités ouvertes", with_people(open_checks)]
    when "late" then ["Non-conformités en retard (rouge)", with_people(late_checks)]
    when "tri" then tri_detail(filter)
    when "lost_after" then ["Jouets jetés après valorisation", lost_after]
    else valo_detail(filter)
    end
  end

  # Écarté à l'entrée : une raison d'écarter est enregistrée ou, avant le
  # 16/11/2026 (pas encore de raisons), le journal dit « a jeté directement ».
  def discarded_at_entry?(toy)
    toy[:causes].any? || (LOST_STATUSES.include?(toy[:status]) && legacy_discard_ids.include?(toy[:id]))
  end

  def legacy_discard_ids
    @legacy_discard_ids ||= Action.where(actionable_type: "Toy", actionable_id: toys_out.map { |toy| toy[:id] })
                                  .where("content LIKE ?", "%a jeté directement le jouet%").pluck(:actionable_id).to_set
  end

  def box_creators(box_ids)
    Action.where(actionable_type: "Box", actionable_id: box_ids)
          .select("DISTINCT ON (actionable_id) actionable_id, user_id")
          .order("actionable_id, created_at ASC, id ASC").to_h { |a| [a.actionable_id, a.user_id] }
  end

  private

  # Jouets valorisés puis mis à la corbeille par un admin sur la période, hors ceux déjà
  # comptés (rebut du contrôle qualité) et hors jouets écartés à l'entrée : [[jouet, date], …].
  def trashed_after_valo(known_ids)
    trashed = Action.where(actionable_type: "Toy", created_at: range).where("content LIKE ?", "%a supprimé le jouet%")
                    .order(:created_at).pluck(:actionable_id, :created_at, :user_id).to_h { |id, at, user_id| [id, [at, user_id]] }
    ids = trashed.keys - known_ids
    direct = Action.where(actionable_type: "Toy", actionable_id: ids).where("content LIKE ?", "%a jeté directement le jouet%")
                   .pluck(:actionable_id)
    Toy.suppr.where(id: ids - direct, discard_causes: []).includes(:operator, :category).map { |toy| [toy, trashed[toy.id]] }
  end

  def valo_chart
    checks = QualityCheck.rated.where(round: 1, created_at: range).joins(:toy).pluck("toys.category_id", :decision, :causes)
    refused = checks.select { |_, decision, _| decision == "refused" }
    build_chart(
      title: "Non-conformités VALO par catégorie",
      sub: "Jouets refusés au 1er contrôle sur la période, par catégorie et par cause.",
      unit: "problème", base_label: "Contrôlés", rate_label: "Refusés",
      catalog: QualityCause::CQ.reject(&:retired) + QualityCause::CQ.select(&:retired) + [QualityCause::UNKNOWN],
      items: refused.map { |category_id, _, causes| [category_id, causes.presence || [QualityCause::UNKNOWN.key]] },
      bases: checks.map(&:first).tally,
      note: if reconstructed?
              "Avant le #{measured_since_label}, les contrôles sont reconstitués depuis l'ancien journal : causes approximatives."
            end
    )
  end

  def tri_chart
    build_chart(
      title: "Jouets que le TRI aurait dû écarter, par catégorie",
      sub: "Jouets jetés à la sortie de la caisse pour une cause que le TRI vérifie, par catégorie et par cause.",
      unit: "problème", base_label: "Sortis des caisses", rate_label: "Jetés",
      catalog: QualityCause::DISCARD.select(&:tri),
      items: tri_rejects.map { |toy| [toy[:category_id], toy[:causes] & QualityCause::TRI_KEYS] },
      bases: tri_toys.map { |toy| toy[:category_id] }.tally,
      note: if !tri_measured? then "Non mesuré avant le #{measured_since_label}."
            elsif tri_partial? then "Le TRI n'est mesuré que depuis le #{measured_since_label} : les jours d'avant ne sont pas comptés."
            end
    )
  end

  def activity_chart(operator_id)
    toys = toys_out.reject { |toy| discarded_at_entry?(toy) }
    toys = toys.select { |toy| toy[:operator_id].to_s == operator_id.to_s } if operator_id.present?
    build_chart(
      title: ["Jouets valorisés par catégorie", (short_name(operator_id) if operator_id.present?)].compact.join(" · "),
      sub: "Jouets sortis des caisses et valorisés sur la période (jetés à la sortie de la caisse et brouillons non comptés).",
      unit: "jouet", catalog: [Series.new("valued", "Valorisés")],
      items: toys.map { |toy| [toy[:category_id], ["valued"]] }
    )
  end

  def discard_catalog
    ordered = DISCARD_CHART_ORDER.map { |key| QualityCause.discard(key) } +
              QualityCause::DISCARD.reject { |cause| DISCARD_CHART_ORDER.include?(cause.key) }
    ordered.map { |cause| Series.new(cause.key, cause.tri ? "#{cause.label} · TRI" : cause.label) } +
      [Series.new(QualityCause::UNKNOWN.key, "Raison non enregistrée")]
  end

  def lost_before_charts
    toys = lost_before
    creators = box_creators(toys_out.map { |toy| toy[:box_id] }.uniq)
    people = user_names(toys_out.map { |toy| toy[:operator_id] } + creators.values)
    causes = ->(toy) { toy[:causes].presence || [QualityCause::UNKNOWN.key] }
    common = { unit: "raison", catalog: discard_catalog, rate_label: "Jetés" }
    [
      build_chart(**common, title: "Par catégorie", sub: "Quelles catégories sont le plus jetées à la sortie de la caisse, et pourquoi.",
                            base_label: "Sortis des caisses", items: toys.map { |toy| [toy[:category_id], causes.call(toy)] },
                            bases: toys_out.map { |toy| toy[:category_id] }.tally),
      build_chart(**common, title: "Par personne qui jette", row_label: "Personne", names: people,
                            sub: "Qui jette, et pourquoi. Une personne qui jette beaucoup plus que les autres jette peut-être trop : " \
                                 "ses jetés pèsent aussi sur le résultat de ceux qui ont rempli les caisses.",
                            base_label: "Sortis par elle", items: toys.map { |toy| [toy[:operator_id], causes.call(toy)] },
                            bases: toys_out.map { |toy| toy[:operator_id] }.tally),
      build_chart(**common, title: "Par responsable de la caisse (TRI)", row_label: "Personne", names: people,
                            sub: "Dans les caisses de qui les jouets ont été jetés. Seules les raisons marquées « TRI » sont des " \
                                 "jouets que le tri aurait dû écarter.",
                            base_label: "Sortis de ses caisses", items: toys.map { |toy| [creators[toy[:box_id]], causes.call(toy)] },
                            bases: toys_out.map { |toy| creators[toy[:box_id]] }.tally)
    ]
  end

  def lost_after_charts
    rows = lost_after
    creators = box_creators(rows.map { |row| row[:toy].box_id }.uniq)
    people = user_names(rows.flat_map { |row| [row[:toy].operator_id, row[:by_id]] } + creators.values)
    catalog = (LOST_ROUNDS.values + ["Corbeille"]).map { |label| Series.new(label, label) }
    common = { unit: "jouet", catalog: catalog, row_label: "Personne", names: people }
    [
      build_chart(**common, title: "Par valoriste",
                            sub: "Qui avait valorisé les jouets jetés ensuite : du temps de valorisation dépensé pour rien.",
                            items: rows.map { |row| [row[:toy].operator_id, [row[:how]]] }),
      build_chart(**common, title: "Par personne qui a jeté",
                            sub: "Qui a décidé de jeter : au contrôle qualité, à l'arbitrage, ou par la corbeille.",
                            items: rows.map { |row| [row[:by_id], [row[:how]]] }),
      build_chart(**common, title: "Par responsable de la caisse (TRI)", sub: "De quelles caisses venaient ces jouets.",
                            items: rows.map { |row| [creators[row[:toy].box_id], [row[:how]]] })
    ]
  end

  def user_names(ids)
    User.where(id: ids.uniq.compact).pluck(:id, :email).to_h { |id, email| [id, email.split("@").first] }
  end

  # items : [[clé de ligne, [clés de cause]], …], un élément par jouet. bases : { clé de ligne => jouets examinés }.
  # Ligne = catégorie de jouet par défaut, ou une personne (names : { id => nom }).
  # La couleur d'une cause tient à sa place dans le catalogue, pas à son rang sur la période :
  # elle ne change pas d'une période à l'autre.
  def build_chart(title:, sub:, unit:, catalog:, items:, bases: nil, base_label: nil, rate_label: nil, note: nil,
                  names: nil, row_label: "Catégorie")
    extra = catalog.drop(CHART_COLORS)
    series = catalog.first(CHART_COLORS).each_with_index.map do |cause, i|
      Series.new(cause.key, cause.label, catalog.one? ? "single" : i + 1)
    end
    series << Series.new("other", extra.size == 1 ? extra.first.label : "Autres causes", "other") if extra.any?
    known = series.to_h { |serie| [serie.key, true] }
    unnamed = names ? "?" : "À choisir"
    names ||= Category.where(id: items.map(&:first).uniq.compact).pluck(:id, :name).to_h
    rows = items.group_by(&:first).map do |row_key, group|
      segments = group.flat_map(&:last).map { |key| known[key] ? key : "other" }.tally
      base = bases && bases[row_key].to_i
      { name: names[row_key] || unnamed, total: segments.values.sum, toys: group.size, segments: segments,
        base: base, rate: (rate(group.size, base) if base && reliable?(base)) }
    end
    rows.sort_by! { |row| [-row[:total], row[:name]] }
    used = rows.flat_map { |row| row[:segments].keys }.uniq
    { title: title, sub: sub, note: note, unit: unit, series: series.select { |serie| used.include?(serie.key) },
      rows: rows, max: rows.map { |row| row[:total] }.max.to_i, base_label: base_label, rate_label: rate_label, row_label: row_label }
  end

  def valo_detail(filter)
    checks = QualityCheck.refused.where(created_at: range).includes(toy: %i[operator assignee quality_checks])
    titles = []
    if filter[:cause].to_s == QualityCause::UNKNOWN.key
      checks = checks.where(causes: [])
      titles << QualityCause::UNKNOWN.label
    elsif (cause = QualityCause.cq(filter[:cause].to_s))
      checks = checks.where("? = ANY(causes)", cause.key)
      titles << cause.label
    end
    if filter[:operator_id].present?
      checks = checks.where(operator_id: filter[:operator_id])
      titles << short_name(filter[:operator_id])
    end
    if (monday = parse_date(filter[:week]))
      checks = QualityCheck.refused.where(round: 1, created_at: monday.beginning_of_day..(monday + 6).end_of_day)
                           .includes(toy: %i[operator assignee quality_checks])
      titles = ["Refus de la semaine #{monday.cweek}"]
    end
    rows = checks.order(created_at: :desc).limit(200).to_a
    # Clic sur le nom d'une personne : ses refus de la période, plus ce qu'elle a à reprendre en ce
    # moment, même refusé avant la période — sinon une personne affichée avec des non-conformités
    # à reprendre ouvrait une liste vide (Cyrille, 23/12/2026).
    if filter[:operator_id].present? && filter[:cause].blank? && monday.nil?
      still_open = with_people(open_checks.select { |check| check.operator_id == filter[:operator_id].to_i })
      rows = (rows + (still_open - rows)).sort_by(&:created_at).reverse
      titles << "refus de la période et non-conformités à reprendre"
    end
    [titles.presence&.join(" · ") || "Tous les refus de la période", rows]
  end

  def tri_detail(filter)
    toys = Toy.where(created_at: range, status: LOST_STATUSES).where.not(discard_causes: []).includes(:operator, :box)
    title = "Jouets jetés à la sortie de la caisse"
    if (cause = QualityCause.discard(filter[:cause].to_s))
      toys = toys.where("? = ANY(discard_causes)", cause.key)
      title = "Jetés à la sortie de la caisse · #{cause.label}"
    end
    list = toys.order(created_at: :desc).limit(200).to_a
    if filter[:sorter_id].present?
      creators = box_creators(list.map(&:box_id).uniq)
      list = list.select { |toy| creators[toy.box_id].to_s == filter[:sorter_id].to_s && toy.discard_causes.intersect?(QualityCause::TRI_KEYS) }
      title = "Jetés à la sortie de la caisse · caisses de #{short_name(filter[:sorter_id])}"
    end
    [title, list]
  end

  # Le panneau de détail affiche l'opérateur de chaque jouet : chargés en une fois.
  def with_people(checks)
    ActiveRecord::Associations::Preloader.new(records: checks.map(&:toy), associations: %i[operator assignee]).call
    checks
  end

  def short_name(user_id)
    User.find_by(id: user_id)&.email.to_s.split("@").first || "?"
  end

  def parse_date(value)
    Date.iso8601(value.to_s)
  rescue ArgumentError
    nil
  end

  def rate(part, total) = total.to_i.zero? ? nil : (part * 100.0 / total).round

  def average_days(records, &)
    return nil if records.empty?

    (records.sum(&) / records.size.to_f).round(1)
  end
end
