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
# Limites connues : l'appli ne sait pas à quel poste est la personne. Une demi-journée passée au tri
# ou au contrôle qualité compte en entier au dénominateur (réglé plus tard par les fonctions au
# login) ; une absence sur une partie de la demi-journée aussi. Le temps payé n'est connu que par
# demi-journée : il n'y a pas de saturation par catégorie, seulement la répartition du temps produit.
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
    @names ||= User.where(id: cells.keys.map(&:first).uniq).pluck(:id, :email).to_h { |id, email| [id, email.split("@").first] }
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
      stamps.each { |(user_id, date, half), minutes| cells[[user_id, date]][:paid] += paid_minutes(half, minutes.max) }
      cells
    end
  end

  # Demi-journée entière, prolongée jusqu'au dernier enregistrement fait avant la déconnexion automatique.
  def paid_minutes(half, last)
    finish, cutoff = half == :am ? [setting.am_end, setting.am_cutoff] : [setting.pm_end, setting.pm_cutoff]
    setting.half_day_minutes(half) + (last > finish ? [last, cutoff].min - finish : 0)
  end
end
