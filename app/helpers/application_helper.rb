module ApplicationHelper
  # Durée en clair : 225 → « 3 h 45 », 40 → « 40 min ».
  # QR code en SVG (noir sur blanc, marge de 4 cases), dessiné à partir de la grille de rqrcode_core.
  def qr_svg(text, label:)
    qr = RQRCodeCore::QRCode.new(text, level: :m)
    side = qr.module_count + 8
    path = qr.modules.each_with_index.flat_map do |row, y|
      row.each_with_index.filter_map { |dark, x| "M#{x + 4} #{y + 4}h1v1h-1z" if dark }
    end.join
    tag.svg(tag.rect(width: side, height: side, fill: "#fff") + tag.path(d: path, fill: "#000"),
            xmlns: "http://www.w3.org/2000/svg", viewBox: "0 0 #{side} #{side}", class: "qr-svg", role: "img",
            'aria-label': label, 'shape-rendering': "crispEdges")
  end

  def duration_label(minutes)
    hours, rest = minutes.to_f.round.divmod(60)
    hours.zero? ? "#{rest} min" : "#{hours} h #{format('%02d', rest)}"
  end

  # Jour court en français, sans fichier de traduction : « mar. 15/12 ».
  def short_day(date) = "#{%w[dim. lun. mar. mer. jeu. ven. sam.][date.wday]} #{date.strftime('%d/%m')}"

  # Écart en points, signé : +5 pts, −16 pts.
  def points_label(gap)
    return "–" if gap.nil?
    return "0 pt" if gap.zero?

    "#{gap.negative? ? '−' : '+'}#{gap.abs} pts"
  end

  # Bandeau d'un jouet refusé au contrôle qualité : orange tant que le délai est
  # tenu, rouge au-delà de `red_after_days` jours ouvrés (réglage des admins).
  def cq_banner(toy)
    check = toy.open_check
    days = check&.working_days_open
    @cq_red_after ||= QualitySetting.current.red_after_days
    late = check.present? && toy.review? && days > @cq_red_after
    label = toy.arbitrage? ? "À arbitrer" : "CQ refusé"
    since = if days.nil?
              nil
            else
              (days.zero? ? "aujourd'hui" : "#{days} j")
            end
    icon = toy.arbitrage? ? "fa-scale-balanced" : "fa-triangle-exclamation"
    content_tag(:div, class: "toy-card-review-badge #{'toy-card-review-badge--late' if late}") do
      # Emplacement sur l'étagère des non-conformités : où aller chercher le jouet.
      slot = check&.nc_slot_label
      safe_join([tag.i(class: "fa-solid #{icon}", aria: { hidden: true }), " ",
                 [label, since, ("en retard" if late)].compact.join(" · "),
                 (if slot
                    tag.span(class: "toy-card-nc-slot", title: "Emplacement sur l'étagère des non-conformités") do
                      safe_join([tag.i(class: "fa-solid fa-location-dot", aria: { hidden: true }), slot])
                    end
                  end)].compact)
    end
  end

  # Liste des emplacements de l'étagère des non-conformités, avec le nombre de
  # jouets déjà posés sur chacun. `except` : le refus qu'on est en train de
  # corriger, pour que le jouet ne se compte pas lui-même.
  def nc_slot_options(selected, except: nil)
    occupancy = QualityCheck.nc_occupancy
    occupancy[except.nc_slot] -= 1 if except&.nc_slot && occupancy[except.nc_slot]
    slots = QualitySetting.current.nc_slot_range.map do |n|
      count = occupancy[n].to_i
      [count.zero? ? "NC #{n}" : "NC #{n} · déjà #{count} jouet#{'s' if count > 1}", n]
    end
    options_for_select(slots, selected.to_s.to_i)
  end

  # Un jouet peut ne pas (encore) avoir de catégorie : créé depuis une caisse
  # « Grosses pièces », il n'hérite pas de celle de la caisse et attend le choix
  # de l'opérateur. Les badges affichent alors un point d'interrogation.
  def category_icon(category)
    return "fa-circle-question" unless category

    category.icon.presence || "fa-tag"
  end

  def category_name(category)
    category&.name || "À choisir"
  end

  # Double gift icon representing a collection of toys (jouets).
  # Use single fa-gift for a specific toy, this helper for lists/counts.
  def toys_icon(html_class: nil, style: nil)
    span_style = "display:inline-block;position:relative;width:1.2em;height:1.1em;vertical-align:middle;"
    span_style += style if style
    content_tag(:span, style: span_style, class: html_class) do
      tag.i(class: "fa-solid fa-gift", aria: { hidden: true },
            style: "position:absolute;font-size:0.7em;top:0;left:0;") +
        tag.i(class: "fa-solid fa-gift", aria: { hidden: true },
              style: "position:absolute;font-size:0.7em;bottom:0;right:0;")
    end
  end

  # Vignette des cartes jouet (listes) : la carte fait 200 px de haut, inutile d'envoyer la
  # photo de 1600 px. On demande à Cloudinary une image recadrée à la taille de la carte
  # (720×400, nette sur un écran haute densité), en WebP/AVIF quand le téléphone le
  # supporte : ~4× moins de bande passante. Hors Cloudinary (dev, tests) : photo d'origine.
  TOY_THUMB_TRANSFORMATION = { width: 720, height: 400, crop: :fill, gravity: :center,
                               quality: :auto, fetch_format: :auto }.freeze

  # Bandeau « À terminer » : [mes brouillons, ceux des autres]. Un opérateur ne voit que les
  # siens (ou ceux qu'on lui a confiés) ; pour un admin, « les siens » = ceux sur lesquels il a agi.
  def split_drafts(drafts)
    drafts = drafts.to_a
    return [drafts, []] unless current_user.lead?

    own_ids = Action.where(actionable_type: drafts.first.class.name, actionable_id: drafts.map(&:id), user: current_user)
                    .distinct.pluck(:actionable_id)
    drafts.partition { |draft| own_ids.include?(draft.id) }
  end

  # Prix affiché sur une carte ou une fiche : le vrai prix fixé au contrôle qualité
  # s'il existe, sinon le prix suggéré par l'IA. « 12 € », ou « 12,50 € » s'il y a des centimes.
  def toy_price_label(toy)
    euros(toy.real_price || toy.price)
  end

  def euros(amount)
    return if amount.nil?

    whole = amount.to_d == amount.to_d.round
    "#{number_with_precision(amount, precision: whole ? 0 : 2, separator: ',', delimiter: '')} €"
  end

  def toy_thumb_tag(toy)
    blob = toy.photo.blob
    src = if defined?(ActiveStorage::Service::CloudinaryService) && blob.service.is_a?(ActiveStorage::Service::CloudinaryService)
            blob.service.url(blob.key, filename: blob.filename, content_type: blob.content_type,
                                       transformation: TOY_THUMB_TRANSFORMATION.dup)
          else
            toy.photo
          end
    # lazy : seules les cartes visibles à l'écran sont téléchargées
    image_tag src, alt: "Photo du jouet J#{toy.id}", class: "toy-card-img", loading: "lazy", decoding: "async"
  end
end
