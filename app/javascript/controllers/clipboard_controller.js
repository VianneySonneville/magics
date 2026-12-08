import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["source"]
  async copy(event) {
    await navigator.clipboard.writeText(this.sourceTarget.value)
    const btn = event.currentTarget
    const label = btn.textContent
    btn.textContent = "Copié ✓"
    setTimeout(() => (btn.textContent = label), 1500)
  }
}
