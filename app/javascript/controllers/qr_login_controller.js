import { Controller } from "@hotwired/stimulus"

// Connexion par QR code : le jeton est après le « # » de l'adresse. On l'efface de
// l'adresse (il ne reste pas dans l'historique) et on envoie le formulaire.
export default class extends Controller {
  static targets = ["form", "token", "wait", "help"]

  connect() {
    const token = window.location.hash.slice(1)
    if (!token) return

    history.replaceState(null, "", window.location.pathname)
    this.tokenTarget.value = token
    this.helpTarget.classList.add("d-none")
    this.waitTarget.classList.remove("d-none")
    this.formTarget.requestSubmit()
  }
}
