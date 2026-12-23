import { Controller } from "@hotwired/stimulus"

// Annuler un refus du contrôle qualité (toys/edit_refusal) : la fenêtre de confirmation
// demande pourquoi. Le bouton ne se libère qu'une fois le commentaire écrit ; le serveur
// le vérifie aussi (QualityControl#cancel_refusal).
export default class extends Controller {
  static targets = ["comment", "confirm", "hint"]

  connect() {
    this.refresh()
  }

  refresh() {
    const written = this.commentTarget.value.trim() !== ""
    this.confirmTarget.disabled = !written
    this.hintTarget.hidden = written
  }
}
