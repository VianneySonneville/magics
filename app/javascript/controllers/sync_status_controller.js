import { Controller } from "@hotwired/stimulus"

// Interroge /sync.json pendant la synchro Scryfall et affiche la progression.
export default class extends Controller {
  static values = { url: String, running: Boolean }
  static targets = ["box", "bar"]

  connect() {
    // Juste après un import, le job démarre en arrière-plan : on surveille quelques secondes.
    this.poll(this.runningValue ? 0 : 5)
  }
  disconnect() { clearTimeout(this.timer) }

  async poll(idleChecks) {
    const res = await fetch(this.urlValue, { headers: { Accept: "application/json" } })
    const s = await res.json()
    if (s.running) {
      this.barTarget.hidden = false
      const pct = s.total ? Math.round((s.done / s.total) * 100) : 0
      this.barTarget.firstElementChild.style.width = `${pct}%`
      this.boxTarget.innerHTML = `<p>Synchronisation Scryfall — ${s.phase || "en cours"}… ${s.done}/${s.total}</p>`
      this.wasRunning = true
      this.timer = setTimeout(() => this.poll(0), 1000)
    } else if (this.wasRunning) {
      window.location.reload()
    } else if (idleChecks > 0) {
      this.timer = setTimeout(() => this.poll(idleChecks - 1), 1000)
    }
  }
}
