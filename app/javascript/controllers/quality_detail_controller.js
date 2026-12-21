import { Controller } from "@hotwired/stimulus"

// Tableau de bord : tout chiffre cliquable ouvre la liste des jouets concernés
// dans une fenêtre par-dessus la page (plein écran sur téléphone). On la voit
// tout de suite, et en la fermant on retrouve sa place dans le tableau de bord.
// Le contenu est chargé dans le turbo-frame `quality-detail` placé dans la fenêtre.
export default class extends Controller {
  static targets = ["modal", "frame"]

  // Retour depuis la fiche d'un jouet ouverte depuis la liste : Turbo réaffiche la
  // page telle qu'elle était, fenêtre ouverte, mais c'est une copie que Bootstrap ne
  // connaît pas — la croix, Échap et le clic à côté ne faisaient plus rien. On remet
  // la copie à zéro puis on rouvre la fenêtre pour de bon, avec la liste déjà chargée
  // (on reprend là où on en était). Sur un simple aperçu du cache, on la laisse fermée.
  modalTargetConnected(modal) {
    if (!modal.classList.contains("show")) return

    modal.classList.remove("show")
    modal.style.display = ""
    modal.removeAttribute("aria-modal")
    modal.removeAttribute("role")
    document.querySelectorAll(".modal-backdrop").forEach(backdrop => backdrop.remove())
    document.body.classList.remove("modal-open")
    document.body.style.removeProperty("overflow")
    document.body.style.removeProperty("padding-right")
    if (!document.documentElement.hasAttribute("data-turbo-preview")) this.show()
  }

  open(event) {
    const link = event.target.closest("a[data-turbo-frame='quality-detail'], .quality-trend a")
    if (!link) return

    // Turbo n'intercepte pas les liens d'un dessin SVG (la courbe) : on charge le cadre à la main.
    if (link.closest("svg")) {
      event.preventDefault()
      this.frameTarget.src = link.getAttribute("href")
    }
    this.show()
  }

  show() {
    window.bootstrap.Modal.getOrCreateInstance(this.modalTarget).show()
  }

  print() {
    window.print()
  }
}
