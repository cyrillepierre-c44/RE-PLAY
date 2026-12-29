# Applique une décision du contrôle qualité à un jouet (écran « Contrôle
# qualité » des admins) : met à jour le jouet, enregistre le QualityCheck du tour
# et ferme les non-conformités précédentes. Tout ou rien.
#
# Parcours : 1er tour → mise en vente, ou refus (jouet « CQ refusé », à
# reprendre par l'opérateur). Après retraitement, 2e tour → mise en vente, ou
# 2e refus : la boucle s'arrête, le jouet passe « À arbitrer » et un admin
# choisit sa destination (vendre en l'état ou rebut). Le rebut peut aussi être
# décidé dès le 1er tour. Vrac et don ne se décident plus au contrôle depuis le
# 11/12/2026 (les anciens contrôles « vrac » / « don » restent dans l'historique).
#
# Le contrôle ne touche pas aux six critères du jouet : ils restent ce que
# l'opérateur a saisi. Ce que le contrôleur a vu, ce sont les causes du refus
# ou du rebut.
#
# Étape PRIX séparée (29/12/2026) : le contrôle n'écrit plus le prix. Un jouet accepté
# passe « Prix à fixer » (`pricing`) ; le poste PRIX fixe le vrai prix (`#price`,
# `real_price` obligatoire — `price` reste le prix suggéré par l'IA) et le jouet est mis
# en vente, ou il le refuse (`stage: "prix"`) : même parcours qu'un refus du contrôle,
# le jouet retourne chez le valoriste et le refus compte pour lui.
#
# Tout refus (1er tour : jouet renvoyé à l'opérateur ; 2e tour : jouet à
# arbitrer) exige l'emplacement de l'étagère des non-conformités où le
# contrôleur pose le jouet (`nc_slot`, NC 1 … NC <QualitySetting#nc_slots>) :
# celui qui en a la charge doit savoir où le prendre. Le rebut n'en a pas.
class QualityControl
  # valeur du bouton → [décision enregistrée, statut du jouet]
  OUTCOMES = {
    "market" => %w[accepted market],
    "review" => %w[refused review],
    "suppr" => %w[discarded suppr]
  }.freeze

  attr_reader :toy, :check

  # stage : "cq" (contrôle qualité, arbitrage) ou "prix" (poste PRIX).
  def initialize(toy, checker:, stage: "cq")
    @toy = toy
    @checker = checker
    @stage = stage
  end

  def prix? = @stage == "prix"

  # Tour du prochain contrôle : on compte les REFUS déjà reçus, pas les contrôles.
  # Le 2e tour est celui qui suit un refus et une reprise par l'opérateur. Un jouet
  # déjà validé puis refusé (erreur de bouton rattrapée, jouet repris en rayon) n'a
  # jamais été repris : son refus est un 1er refus, il part « CQ refusé » chez
  # l'opérateur. Avant le 21/12/2026 on comptait tous les contrôles, et un tel jouet
  # passait directement « À arbitrer » sans que l'opérateur le voie (J10346, J332).
  def round
    return QualityCheck::ARBITRATION_ROUND if toy.arbitrage?

    [toy.quality_checks.refused.count + 1, 2].min
  end

  def comment_required_to_accept? = round > 1

  def decide(outcome:, causes: [], comment: nil, nc_slot: nil, attributes: {})
    decision, status = OUTCOMES.fetch(outcome) { return add_error("Décision inconnue.") && false }
    if decision == "refused" && toy.arbitrage?
      add_error("Un jouet à arbitrer ne peut plus être renvoyé en revalorisation.")
      return false
    end
    return add_error("Le poste PRIX fixe le prix ou refuse le jouet.") && false if prix? && decision != "refused"

    # Accepté : le jouet attend son prix (un jouet déjà en vente y reste, simple correction).
    status = "pricing" if decision == "accepted" && !toy.market?

    current_round = round
    status = "arbitrage" if decision == "refused" && current_round == 2
    record = !(decision == "accepted" && toy.market?) # simple correction d'un jouet déjà en vente

    Toy.transaction do
      @check = build_check(decision, current_round, causes, comment) if record
      slot_missing = decision == "refused" && !assign_nc_slot(nc_slot)
      toy.assign_attributes(attributes.merge(status: status))
      toy.operator_note = nil if decision == "refused" # libère la note du tour suivant
      saved = toy.valid? && (!record || @check.valid?)
      copy_check_errors if record
      if decision == "discarded" && @check.causes.empty?
        add_error("Problèmes détectés à cocher : au moins un problème")
        saved = false
      end
      if slot_missing
        add_error("Emplacement à choisir : où le jouet est posé sur l'étagère (NC 1 à NC #{QualitySetting.current.nc_slots})")
        saved = false
      end
      raise ActiveRecord::Rollback unless saved

      toy.quality_checks.unresolved.update_all(resolved_at: Time.current) if record
      toy.save!
      @check&.save!
    end
    toy.quality_checks.reset if record
    toy.errors.empty?
  end

  # Poste PRIX : fixe le vrai prix et met le jouet en vente (ou corrige le prix d'un
  # jouet déjà en vente).
  def price(real_price:)
    return add_error("Ce jouet n'attend pas de prix.") && false unless toy.pricing? || toy.market?

    toy.assign_attributes(real_price: real_price, status: "market", priced_by: @checker, priced_at: Time.current)
    toy.valid?
    add_error("Le vrai prix du jouet est obligatoire pour la mise en vente") if toy.real_price.blank? && toy.errors[:real_price].empty?
    return false if toy.errors.any?

    toy.save!
  end

  # ── Le contrôleur s'est trompé ──────────────────────────────────────────
  # Tant que le refus n'a pas été retraité (jouet encore « CQ refusé » ou « À
  # arbitrer »), le contrôle peut le corriger ou l'annuler. Demandé par Cyrille
  # le 15/12/2026.

  # Le refus en cours, s'il est encore modifiable.
  def correctable_check
    check = toy.open_check
    check if check&.correctable?
  end

  # Corrige le refus en cours : causes, commentaire, emplacement sur l'étagère.
  # Mêmes règles qu'au refus (au moins une cause, commentaire obligatoire,
  # emplacement obligatoire — sauf pour un ancien refus qui n'en avait pas).
  def amend(causes:, comment:, nc_slot:)
    @check = correctable_check or return add_error("Ce refus ne peut plus être modifié.") && false
    slot_required = @check.nc_slot.present? || nc_slot.present?
    @check.assign_attributes(causes: Array(causes).compact_blank, cq_comment: comment.to_s.strip.presence)
    slot_missing = slot_required && !assign_nc_slot(nc_slot)
    @check.valid?
    copy_check_errors
    add_error("Emplacement à choisir : où le jouet est posé sur l'étagère (NC 1 à NC #{QualitySetting.current.nc_slots})") if slot_missing
    return false if toy.errors.any?

    @check.save!
  end

  # Annule le refus en cours, comme s'il n'avait pas eu lieu : le contrôle est
  # supprimé (il ne compte plus comme non-conformité), le jouet retrouve son
  # état d'avant et la note de l'opérateur revient. La trace reste dans le
  # journal des actions.
  # Annuler un refus efface une non-conformité : le contrôleur dit pourquoi (obligatoire,
  # demandé par Cyrille le 23/12/2026). Sa phrase s'écrit à la ligne sous la note de
  # l'opérateur, qui revient sur le jouet, avec son nom en tête : le contrôle suivant la lit,
  # puis elle est figée avec la note dans l'historique du tour.
  def cancel_refusal(comment:)
    @check = correctable_check or return add_error("Ce refus ne peut plus être annulé.") && false
    comment = comment.to_s.strip
    return add_error("Pour annuler ce refus, écrivez pourquoi.") && false if comment.empty?

    Toy.transaction do
      # Le refus avait fermé la non-conformité du tour précédent : on la rouvre.
      reopened = toy.quality_checks.refused.where.not(id: @check.id)
                    .where(resolved_at: (@check.created_at - 5.seconds)..@check.created_at)
      # Cas rare : jouet refusé une 2e fois sans avoir été retraité → il redevient « CQ refusé ».
      back_to_review = reopened.where(reworked_at: nil).exists?
      reopened.update_all(resolved_at: nil)
      note = [toy.operator_note.presence || @check.operator_comment, "#{@checker.full_name} : #{comment}"]
      # Un refus du poste PRIX annulé : le jouet attend de nouveau son prix.
      back = @check.stage == "prix" ? "pricing" : "pending"
      toy.update!(status: back_to_review ? "review" : back, operator_note: note.compact.join("\n"))
      @check.destroy!
    end
    toy.quality_checks.reset
    true
  end

  private

  def build_check(decision, current_round, causes, comment)
    # QualityCheck.new (et non toy.quality_checks.build) : un contrôle refusé à la
    # validation ne doit pas rester accroché à l'historique affiché du jouet.
    QualityCheck.new(
      toy: toy, round: current_round, decision: decision, checker: @checker, operator_id: toy.operator_id, stage: @stage,
      causes: %w[refused discarded].include?(decision) ? Array(causes).compact_blank : [],
      cq_comment: comment.to_s.strip.presence, operator_comment: toy.operator_note.presence
    )
  end

  def assign_nc_slot(value)
    slot = value.to_s.to_i
    return false unless QualitySetting.current.nc_slot_range.cover?(slot)

    @check.nc_slot = slot
  end

  def copy_check_errors
    @check.errors.each { |error| toy.errors.add(:base, "#{human(error.attribute)} #{error.message}") }
  end

  def human(attribute)
    { causes: "Problèmes détectés", cq_comment: "Commentaire du contrôle qualité" }.fetch(attribute, attribute.to_s)
  end

  def add_error(message)
    toy.errors.add(:base, message)
  end
end
