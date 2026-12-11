import { Controller } from "@hotwired/stimulus"

// Écran de contrôle qualité : « Revaloriser » et « Jeter » ouvrent la même fenêtre
// (problèmes détectés + commentaire). Le bouton de confirmation ne se libère qu'avec
// au moins un problème coché et un commentaire. Le commentaire tapé dans la fenêtre
// est recopié dans celui de la page, seul envoyé au serveur (`quality[comment]`).
export default class extends Controller {
  static targets = ["forReview", "forSuppr", "confirm", "comment", "pageComment", "hint"]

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
    this.commentTarget.value = this.pageCommentTarget.value
    this.refresh()
  }

  refresh() {
    this.pageCommentTarget.value = this.commentTarget.value
    const causes = this.element.querySelectorAll("input[name='quality[causes][]']:checked").length
    const ready = causes > 0 && this.commentTarget.value.trim() !== ""
    this.confirmTargets.forEach(button => { button.disabled = !ready })
    this.hintTarget.hidden = ready
  }
}
