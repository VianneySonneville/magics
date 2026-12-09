import { Controller } from "@hotwired/stimulus"

// Ajout manuel de cartes à la collection : recherche Scryfall (nom FR ou EN), choix, quantité.
// Après un changement, émet l'événement « collection:changed » pour que la grille se recharge.
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c])
const RARITY = { common: "Commune", uncommon: "Peu commune", rare: "Rare", mythic: "Mythique" }

export default class extends Controller {
  static targets = ["q", "results", "manual", "status"]
  static values = { searchUrl: String, itemsUrl: String }

  connect() {
    this.loadManual()
  }

  search() {
    clearTimeout(this.timer)
    const q = this.qTarget.value.trim()
    if (q.length < 2) { this.resultsTarget.innerHTML = ""; return }
    this.timer = setTimeout(() => this.runSearch(q), 350)
  }

  async runSearch(q) {
    this.resultsTarget.innerHTML = '<p class="muted small">Recherche sur Scryfall…</p>'
    const res = await fetch(`${this.searchUrlValue}?q=${encodeURIComponent(q)}`, { headers: { Accept: "application/json" } })
    const data = await res.json()
    if (q !== this.qTarget.value.trim()) return // une autre recherche a été lancée entre-temps
    if (!res.ok) { this.resultsTarget.innerHTML = `<p class="bad small">${esc(data.error)}</p>`; return }
    this.resultsTarget.innerHTML = data.length
      ? data.map((c) => `
        <div class="add-result">
          ${c.image ? `<img src="${esc(c.image)}" loading="lazy" alt="">` : ""}
          <div class="add-info">
            <b>${esc(c.printed_name || c.name)}</b>
            ${c.printed_name && c.printed_name !== c.name ? `<small>${esc(c.name)}</small>` : ""}
            <small>${esc(c.type_line || "")}</small>
            <small>${esc(RARITY[c.rarity] || c.rarity)} · ${esc(c.set_name)}${c.owned ? ` · <span class="ok">déjà ${c.owned} dans ta collection</span>` : ""}</small>
            <div class="row">
              <input type="number" min="1" max="99" value="1" class="w-xs" data-qty>
              <button class="btn btn-sm btn-primary" data-action="card-adder#add" data-id="${esc(c.scryfall_id)}">Ajouter</button>
            </div>
          </div>
        </div>`).join("")
      : '<p class="muted small">Aucune carte Arena trouvée avec ce nom.</p>'
  }

  async add(e) {
    const btn = e.currentTarget
    const qty = btn.closest(".add-result").querySelector("[data-qty]").value
    btn.disabled = true
    try {
      const data = await this.send(this.itemsUrlValue, "POST", { scryfall_id: btn.dataset.id, quantity: qty })
      this.statusTarget.innerHTML = `<span class="ok">✓ ${esc(data.message)}</span>`
      this.changed()
    } catch (err) {
      this.statusTarget.innerHTML = `<span class="bad">${esc(err.message)}</span>`
    } finally {
      btn.disabled = false
    }
  }

  async loadManual() {
    const res = await fetch(this.itemsUrlValue, { headers: { Accept: "application/json" } })
    const items = await res.json()
    this.manualTarget.innerHTML = items.length
      ? `<h4>Ajoutées à la main (${items.length})</h4>` + items.map((i) => `
        <div class="manual-row">
          <span>${esc(i.name_fr || i.name)} <small class="muted">${esc((i.set_code || "").toUpperCase())}</small></span>
          <input type="number" min="0" max="99" value="${i.quantity}" class="w-xs" data-action="change->card-adder#update" data-id="${i.id}" title="0 pour retirer">
          <button class="link danger" data-action="card-adder#remove" data-id="${i.id}" title="Retirer de la collection">✕</button>
        </div>`).join("")
      : ""
  }

  async update(e) {
    await this.send(`${this.itemsUrlValue}/${e.currentTarget.dataset.id}`, "PATCH", { quantity: e.currentTarget.value })
    this.changed()
  }

  async remove(e) {
    if (!confirm("Retirer cette carte de ta collection ?")) return
    await this.send(`${this.itemsUrlValue}/${e.currentTarget.dataset.id}`, "DELETE", {})
    this.changed()
  }

  changed() {
    this.loadManual()
    if (this.qTarget.value.trim().length >= 2) this.runSearch(this.qTarget.value.trim())
    window.dispatchEvent(new CustomEvent("collection:changed"))
  }

  async send(url, method, body) {
    const res = await fetch(url, {
      method,
      headers: { "Content-Type": "application/json", Accept: "application/json",
                 "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content },
      body: JSON.stringify(body),
    })
    const data = await res.json()
    if (!res.ok) throw new Error(data.error || "Erreur")
    return data
  }
}
