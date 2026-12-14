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
# ou du rebut. La mise en vente exige le vrai prix du jouet (`real_price`) ;
# `price` reste le prix suggéré par l'IA.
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

  def initialize(toy, checker:)
    @toy = toy
    @checker = checker
  end

  # Tour du prochain contrôle.
  def round
    return QualityCheck::ARBITRATION_ROUND if toy.arbitrage?

    [toy.quality_checks.rated.count + 1, 2].min
  end

  def comment_required_to_accept? = round > 1

  def decide(outcome:, causes: [], comment: nil, nc_slot: nil, attributes: {})
    decision, status = OUTCOMES.fetch(outcome) { return add_error("Décision inconnue.") && false }
    if decision == "refused" && toy.arbitrage?
      add_error("Un jouet à arbitrer ne peut plus être renvoyé en revalorisation.")
      return false
    end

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
      if status == "market" && toy.real_price.blank?
        add_error("Le vrai prix du jouet est obligatoire pour la mise en vente")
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

  private

  def build_check(decision, current_round, causes, comment)
    # QualityCheck.new (et non toy.quality_checks.build) : un contrôle refusé à la
    # validation ne doit pas rester accroché à l'historique affiché du jouet.
    QualityCheck.new(
      toy: toy, round: current_round, decision: decision, checker: @checker, operator_id: toy.operator_id,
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
