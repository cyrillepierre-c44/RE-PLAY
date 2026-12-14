import { Controller } from "@hotwired/stimulus"

// Écran de contrôle qualité : « Revaloriser » et « Jeter » ouvrent la même fenêtre
// (problèmes détectés). Le commentaire du contrôle s'écrit sur la page, pas dans la
// fenêtre : le bouton de confirmation ne se libère qu'avec au moins un problème coché
// et ce commentaire rempli, sinon la fenêtre dit ce qui manque. Un refus (1er ou 2e
// tour) demande en plus l'emplacement sur l'étagère des non-conformités (NC 1, NC 2…) ;
// « Jeter » ne le demande jamais.
export default class extends Controller {
  static targets = ["forReview", "forSuppr", "confirm", "pageComment", "hint", "needCause", "needComment", "slot", "needSlot"]

  // Vrai prix : le « € » s'ajoute tout seul quand on quitte le champ, et s'efface
  // quand on y revient pour corriger le nombre. Le serveur accepte les deux formes.
  showEuro(event) {
    const typed = event.target.value.replace(/[€\s]/g, "")
    event.target.value = typed === "" ? "" : `${typed} €`
  }

  editPrice(event) {
    event.target.value = event.target.value.replace(/[€\s]/g, "")
  }

  open(event) {
    const suppr = event.params.mode === "suppr"
    this.suppr = suppr
    this.forReviewTargets.forEach(element => { element.hidden = suppr })
    this.forSupprTargets.forEach(element => { element.hidden = !suppr })
    this.refresh()
  }

  refresh() {
    const causes = this.element.querySelectorAll("input[name='quality[causes][]']:checked").length
    const commented = this.pageCommentTarget.value.trim() !== ""
    const placed = !this.hasSlotTarget || this.slotTarget.value !== ""
    const slotOk = this.suppr || placed
    const ready = causes > 0 && commented && slotOk
    // Chaque bouton suit sa propre règle : seul le refus attend l'emplacement.
    this.confirmTargets.forEach(button => {
      button.disabled = !(causes > 0 && commented && (button.value !== "review" || placed))
    })
    this.hintTarget.hidden = ready
    this.needCauseTarget.hidden = causes > 0
    this.needSlotTarget.hidden = causes === 0 || slotOk
    this.needCommentTarget.hidden = causes === 0 || !slotOk || commented
  }
}
