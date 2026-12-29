# Productivité de la valorisation — règles arrêtées par Cyrille le 21/12/2026.
#
#   saturation = temps de gamme produit ÷ temps payé, comparée à une cible (80 % par défaut).
#
# Temps de gamme produit (numérateur), compté le jour de l'enregistrement :
# - jouet valorisé : temps de gamme de sa catégorie (categories.gamme_minutes, saisi par un admin) ;
# - jouet jeté à la sortie de la caisse : QualitySetting#discard_minutes ;
# - reprise d'un jouet refusé : rework_percent % du temps de gamme de sa catégorie, comptée
#   à la personne qui a le jouet en charge (celle à qui il est confié, sinon le valorisateur).
# Un jouet sans catégorie ou d'une catégorie sans temps de gamme compte 0 (signalé : `missing`).
#
# Temps payé (dénominateur) : par demi-journée où la personne a fait au moins une action dans
# l'appli, la demi-journée entière depuis l'heure de début — quelle que soit l'heure de connexion —,
# prolongée jusqu'au dernier enregistrement s'il tombe entre la fin et la déconnexion automatique,
# moins la pause. On valorise ainsi le travail sur le temps pour lequel la personne est payée.
#
# Postes (lot 4, décidé par Cyrille le 29/12/2026) : dès qu'une personne a choisi un poste
# dans la journée (WorkSession), la demi-journée payée reste entière — quelle que soit l'heure
# de connexion — mais se partage entre les postes tenus, au prorata du temps passé à chacun ;
# seule la part du poste VALO va au dénominateur de la saturation. Une demi-journée où un poste
# a été choisi compte même sans rien enregistrer ; une demi-journée sans poste choisi ne compte
# pas. Les jours sans aucune session (avant la mise en place des postes, personne sans case
# cochée) gardent l'ancienne règle : demi-journée entière dès qu'il y a une action.
# TRI, contrôle qualité et PRIX n'ont pas de temps de gamme : `post_rows` donne des volumes par
# heure, sans cible.
#
# Limites connues : une absence sur une partie de la demi-journée compte au dénominateur. Un
# admin qui valorise depuis le poste ADMIN produit sans temps payé à la VALO. Le temps payé
# n'est connu que par demi-journée : pas de saturation par catégorie, seulement la répartition
# du temps produit.
class Productivity
  Series = QualityDashboard::Series
  REWORK = "rework".freeze
  DISCARD = "discard".freeze
  OTHER = "autre".freeze # catégorie hors des sept familles

  attr_reader :range, :setting

  def initialize(range, setting: QualitySetting.current)
    @range = range
    @setting = setting
  end

  def target = setting.target_saturation

  # Postes sans temps de gamme : clé => [ce qu'on compte, ce qu'on précise à côté].
  VOLUME_POSTS = { "tri" => ["caisses", "jouets annoncés"], "cq" => ["jouets contrôlés", "refusés"],
                   "prix" => ["prix fixés", "refusés au PRIX"] }.freeze

  # TRI, contrôle qualité, PRIX : par poste, une ligne par personne — temps payé au poste,
  # volume, volume par heure. { poste => { rows: [...], total: {...} } }, postes sans rien omis.
  def post_rows
    @post_rows ||= VOLUME_POSTS.keys.filter_map do |post|
      volumes = post_volumes(post)
      minutes = Hash.new(0.0)
      post_minutes.each { |(user_id, _), by_post| minutes[user_id] += by_post[post].to_f }
      ids = (volumes.keys | minutes.select { |_, value| value.positive? }.keys)
      next if ids.empty?

      rows = ids.map { |id| post_row(names[id] || "?", minutes[id], *volumes.fetch(id, [0, 0])).merge(id: id) }
      total = post_row("Ensemble", rows.sum { |row| row[:minutes] }, rows.sum { |row| row[:count] }, rows.sum { |row| row[:extra] })
      # Le « par heure » de l'ensemble ne prend que les volumes dont le temps au poste est connu.
      timed = rows.select { |row| row[:minutes].positive? }
      total[:per_hour] = post_row("", total[:minutes], timed.sum { |row| row[:count] }, 0)[:per_hour]
      [post, { rows: rows.sort_by { |row| [-row[:count], row[:name]] }, total: total }]
    end.to_h
  end

  # Les lignes d'une seule personne : { poste => ligne }.
  def person_posts(user_id)
    post_rows.filter_map { |post, data| (row = data[:rows].find { |r| r[:id] == user_id.to_i }) && [post, row] }.to_h
  end

  # Une ligne par personne qui a produit sur la période, de la plus haute saturation à la plus basse.
  def rows
    @rows ||= begin
      rows = cells.group_by { |(user_id, _), _| user_id }.filter_map do |user_id, list|
        days = list.map(&:last)
        next if days.sum { |day| day[:produced] }.zero?

        total(days).merge(id: user_id, name: names[user_id] || "?", days: days.size)
      end
      rows.each { |row| row[:gap_workshop] = row[:saturation] - workshop[:saturation] if row[:saturation] && workshop[:saturation] }
      rows.sort_by { |row| [-row[:saturation].to_i, row[:name]] }
    end
  end

  # Atelier = les personnes qui ont produit sur la période, toutes leurs demi-journées comprises.
  def workshop
    @workshop ||= begin
      ids = cells.group_by { |(user_id, _), _| user_id }.select { |_, list| list.sum { |_, day| day[:produced] }.positive? }.keys
      total(cells.select { |(user_id, _), _| ids.include?(user_id) }.values)
    end
  end

  # Catégories de jouet sans temps de gamme rencontrées sur la période (leurs jouets comptent 0).
  def missing
    cells
    @missing.uniq.sort
  end

  # Graphique d'une personne : un bâton par jour (hauteur = saturation, découpé par famille de
  # catégories), puis ses catégories fortes et faibles — saturation des jours où une famille
  # fait plus de la moitié de son temps produit, face à l'atelier ces jours-là.
  def person(user_id)
    user_id = user_id.to_i
    days = cells.select { |(id, _), _| id == user_id }.sort_by { |(_, date), _| date }.map do |(_, date), day|
      day.merge(date: date, saturation: saturation(day[:produced], day[:paid]), dominant: dominant(day))
    end
    used = days.flat_map { |day| day[:segments].keys }.uniq
    top = [100, target, *days.map { |day| day[:saturation].to_i }].max
    { id: user_id, name: names[user_id] || "?", days: days, series: series.select { |serie| used.include?(serie.key) },
      scale: (top / 20.0).ceil * 20, total: total(days), row: rows.find { |row| row[:id] == user_id },
      families: family_rows(days), lines: line_rows(days) }
  end

  # Couleur fixe par famille (place dans Category::FAMILIES), reprises en dernier, jetés en gris.
  def series
    @series ||= Category::FAMILIES.each_with_index.map { |(key, (label, _)), i| Series.new(key, label, i + 1) } +
                [Series.new(REWORK, "Reprises de jouets refusés", 8), Series.new(OTHER, "Autres catégories", "other"),
                 Series.new(DISCARD, "Jetés à la sortie de la caisse", "other")]
  end

  private

  def saturation(produced, paid) = paid.to_f.positive? ? (produced * 100.0 / paid).round : nil

  # { [user_id, date] => { poste => minutes payées } }, rempli avec `cells`.
  def post_minutes
    cells
    @post_minutes
  end

  def post_row(name, minutes, count, extra)
    { name: name, minutes: minutes.round, count: count, extra: extra,
      per_hour: (minutes.round.positive? ? (count * 60.0 / minutes).round(1) : nil) }
  end

  # { user_id => [volume, précision] } du poste sur la période.
  def post_volumes(post)
    case post
    when "tri"
      boxes = Box.not_draft.where(created_at: range).pluck(:id, :nb_toys).to_h
      creators = Action.where(actionable_type: "Box", actionable_id: boxes.keys)
                       .select("DISTINCT ON (actionable_id) actionable_id, user_id")
                       .order("actionable_id, created_at ASC, id ASC").to_h { |action| [action.actionable_id, action.user_id] }
      boxes.group_by { |id, _| creators[id] }.except(nil).transform_values { |list| [list.size, list.sum { |_, toys| toys.to_i }] }
    when "cq"
      QualityCheck.where(created_at: range, stage: "cq").where.not(checker_id: nil).pluck(:checker_id, :decision)
                  .group_by(&:first).transform_values { |list| [list.size, list.count { |_, decision| decision == "refused" }] }
    else
      priced = Toy.where(priced_at: range).where.not(priced_by_id: nil).group(:priced_by_id).count
      refused = QualityCheck.refused.where(created_at: range, stage: "prix").where.not(checker_id: nil).group(:checker_id).count
      (priced.keys | refused.keys).to_h { |id| [id, [priced[id].to_i + refused[id].to_i, refused[id].to_i]] }
    end
  end

  # Temps passé à chaque poste par demi-journée : { [user_id, date, :am|:pm] => { poste => secondes } }.
  # Une session ne traverse jamais une déconnexion automatique ; celle du matin commence avant.
  def session_seconds
    now = Time.current
    WorkSession.where(started_at: range).each_with_object(Hash.new { |hash, key| hash[key] = Hash.new(0.0) }) do |session, sum|
      local = session.started_at.in_time_zone
      half = (local.hour * 60) + local.min < setting.am_cutoff ? :am : :pm
      sum[[session.user_id, local.to_date, half]][session.post] += [[session.ends_at, now].min - session.started_at, 1].max
    end
  end

  def total(days)
    produced = days.sum { |day| day[:produced] }
    paid = days.sum { |day| day[:paid] }
    sat = saturation(produced, paid)
    { produced: produced.round, paid: paid, saturation: sat, gap_target: (sat - target if sat),
      toys: days.sum { |day| day[:toys] }, reworks: days.sum { |day| day[:reworks] }, discarded: days.sum { |day| day[:discarded] } }
  end

  # Famille de catégories qui fait plus de la moitié du temps produit du jour (nil s'il n'y en
  # a pas ; les reprises et les jetés ne sont pas des familles).
  def dominant(day)
    key, minutes = day[:segments].max_by { |_, value| value }
    key if key && Category::FAMILIES.key?(key) && minutes > day[:produced] / 2.0
  end

  # Détail du calcul d'une personne sur la période : une ligne par catégorie valorisée, puis les
  # reprises, puis les jetés — nombre × temps unitaire = temps produit. La somme des lignes est
  # le temps produit affiché (demandé par Cyrille le 23/12/2026 : comprendre un 202 %).
  def line_rows(days)
    counts = days.each_with_object(Hash.new(0)) { |day, sum| day[:lines].each { |line, count| sum[line] += count } }
    counts.map { |(kind, label, unit), count| { kind: kind, label: label, count: count, unit: unit, minutes: count * unit } }
          .sort_by { |line| [%i[toys reworks discarded].index(line[:kind]), -line[:minutes], line[:label]] }
  end

  def family_rows(days)
    all = cells.transform_values { |day| day.merge(dominant: dominant(day)) }
    rows = days.group_by { |day| day[:dominant] }.filter_map do |key, own|
      next unless key

      mine = total(own)
      shop = total(all.values.select { |day| day[:dominant] == key })
      { key: key, label: series.find { |serie| serie.key == key }.label, days: own.size, saturation: mine[:saturation],
        workshop: shop[:saturation], gap: (mine[:saturation] - shop[:saturation] if mine[:saturation] && shop[:saturation]),
        toys: own.sum { |day| day[:toys] + day[:reworks] + day[:discarded] } }
    end
    rows.sort_by { |row| -row[:days] }
  end

  def names
    @names ||= User.pluck(:id, :email).to_h { |id, email| [id, email.split("@").first] }
  end

  # { [user_id, date] => { paid:, produced:, segments: { famille => minutes }, toys:, reworks:, discarded:,
  #                        lines: { [toys|reworks|discarded, libellé, minutes à l'unité] => nombre } } }
  def cells
    @cells ||= begin
      @missing = []
      cells = Hash.new do |hash, key|
        hash[key] = { paid: 0, produced: 0.0, segments: Hash.new(0.0), toys: 0, reworks: 0, discarded: 0, lines: Hash.new(0) }
      end
      stamps = Hash.new { |hash, key| hash[key] = [] } # [user_id, date, demi-journée] => minutes des enregistrements
      categories = Category.pluck(:id, :name, :gamme_minutes).to_h { |id, name, gamme| [id, [name, gamme&.to_f]] }
      stamp = lambda do |user_id, at|
        local = at.in_time_zone
        minute = (local.hour * 60) + local.min
        stamps[[user_id, local.to_date, minute < setting.pm_start ? :am : :pm]] << minute
        [user_id, local.to_date]
      end
      add = lambda do |cell, key, minutes, counter, label|
        cell[counter] += 1
        cell[:produced] += minutes
        cell[:segments][key] += minutes if minutes.positive?
        cell[:lines][[counter, label, minutes]] += 1
      end
      label = ->(category_id) { categories.dig(category_id, 0) || "Catégorie à choisir" }
      gamme = lambda do |category_id|
        name, minutes = categories[category_id]
        @missing << (name || "Catégorie à choisir") unless minutes
        [Category.family_key(name) || OTHER, minutes.to_f]
      end

      Action.where(created_at: range).where.not(user_id: nil).pluck(:user_id, :created_at)
            .each { |user_id, at| cells[stamp.call(user_id, at)] }
      Toy.not_draft.where(created_at: range).where.not(operator_id: nil)
         .pluck(:operator_id, :created_at, :category_id, :discard_causes, :status).each do |user_id, at, category_id, causes, status|
        cell = cells[stamp.call(user_id, at)]
        # Jeté puis remis en valorisation : c'est un jouet valorisé (comme dans QualityDashboard#toys_out).
        if causes.present? && QualityDashboard::LOST_STATUSES.include?(status)
          next add.call(cell, DISCARD, setting.discard_minutes.to_f, :discarded, "Jetés à la sortie de la caisse")
        end

        key, minutes = gamme.call(category_id)
        add.call(cell, key, minutes, :toys, label.call(category_id))
      end
      QualityCheck.where(reworked_at: range).joins(:toy)
                  .pluck(Arel.sql("COALESCE(toys.assignee_id, quality_checks.operator_id)"), :reworked_at, "toys.category_id")
                  .each do |user_id, at, category_id|
        next unless user_id

        add.call(cells[stamp.call(user_id, at)], REWORK, gamme.call(category_id).last * setting.rework_percent / 100.0, :reworks,
                 label.call(category_id))
      end
      share_paid_time(cells, stamps)
      cells.reject! { |_, day| day[:paid].zero? && day[:produced].zero? }
      cells
    end
  end

  # Temps payé de chaque demi-journée : partagé entre les postes tenus dès que la personne a
  # choisi un poste ce jour-là (seule la part VALO va à la saturation), entier sinon.
  def share_paid_time(cells, stamps)
    sessions = session_seconds
    with_posts = sessions.keys.to_set { |user_id, date, _| [user_id, date] }
    @post_minutes = Hash.new { |hash, key| hash[key] = Hash.new(0.0) }
    (stamps.keys | sessions.keys).each do |key|
      user_id, date, half = key
      paid = paid_minutes(half, stamps.fetch(key, []).max.to_i)
      next cells[[user_id, date]][:paid] += paid unless with_posts.include?([user_id, date])
      next unless sessions.key?(key) # un poste a été choisi ce jour-là, mais pas cette demi-journée

      whole = sessions[key].values.sum
      sessions[key].each { |post, seconds| @post_minutes[[user_id, date]][post] += paid * seconds / whole }
      cells[[user_id, date]][:paid] += (paid * sessions[key]["valo"].to_f / whole).round
    end
  end

  # Demi-journée entière, prolongée jusqu'au dernier enregistrement fait avant la déconnexion automatique.
  def paid_minutes(half, last)
    finish, cutoff = half == :am ? [setting.am_end, setting.am_cutoff] : [setting.pm_end, setting.pm_cutoff]
    setting.half_day_minutes(half) + (last > finish ? [last, cutoff].min - finish : 0)
  end
end
