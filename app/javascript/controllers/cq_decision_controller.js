import { Controller } from "@hotwired/stimulus"

// Écran de contrôle qualité : « Revaloriser » et « Jeter » ouvrent la même fenêtre
// (problèmes détectés). Le commentaire du contrôle s'écrit sur la page, pas dans la
// fenêtre : le bouton de confirmation ne se libère qu'avec au moins un problème coché
// et ce commentaire rempli, sinon la fenêtre dit ce qui manque.
export default class extends Controller {
  static targets = ["forReview", "forSuppr", "confirm", "pageComment", "hint", "needCause", "needComment"]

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
    this.forReviewTargets.forEach(element => { element.hidden = suppr })
    this.forSupprTargets.forEach(element => { element.hidden = !suppr })
    this.refresh()
  }

  refresh() {
    const causes = this.element.querySelectorAll("input[name='quality[causes][]']:checked").length
    const commented = this.pageCommentTarget.value.trim() !== ""
    const ready = causes > 0 && commented
    this.confirmTargets.forEach(button => { button.disabled = !ready })
    this.hintTarget.hidden = ready
    this.needCauseTarget.hidden = causes > 0
    this.needCommentTarget.hidden = causes === 0 || commented
  }
}
