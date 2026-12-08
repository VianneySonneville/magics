import { Controller } from "@hotwired/stimulus"
import { keywordFr } from "lib/keywords_fr"

// Constructeur de deck : la collection est chargée une fois en JSON, puis filtres, deck et statistiques
// sont calculés dans le navigateur (réactivité immédiate). L'enregistrement et Claude passent par Rails.

const DECK_SIZE = 60
const MAX_COPIES = 4
const TYPES = {
  Land: "Terrains", Creature: "Créatures", Planeswalker: "Planeswalkers", Battle: "Batailles",
  Instant: "Éphémères", Sorcery: "Rituels", Artifact: "Artefacts", Enchantment: "Enchantements", Other: "Autres",
}
const TYPE_ORDER = Object.keys(TYPES)
const COLORS = ["W", "U", "B", "R", "G"]
const COLOR_FR = { W: "Blanc", U: "Bleu", B: "Noir", R: "Rouge", G: "Vert", C: "Incolore" }
const RARITY_ORDER = { common: 0, uncommon: 1, rare: 2, mythic: 3 }
const RARITY_ONE = { common: "Commune", uncommon: "Peu commune", rare: "Rare", mythic: "Mythique" }
const RARITY_FR = { common: "Communes", uncommon: "Peu communes", rare: "Rares", mythic: "Mythiques" }
const PAGE = 120

// Sources de couleur conseillées (Frank Karsten, deck de 60 cartes, ~90 % de chances de lancer le sort à temps).
// Clé : nombre de symboles de la couleur -> coût converti -> sources.
function karstenSources(pips, cmc) {
  if (pips >= 3) return 23
  if (pips === 2) return cmc <= 2 ? 21 : cmc === 3 ? 18 : 16
  return cmc <= 1 ? 14 : cmc === 2 ? 13 : cmc === 3 ? 12 : 10
}

// minuscules sans accents, pour comparer des mots
const norm = (s) => String(s || "").toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "")
// Rôle d'une carte, déduit de son texte anglais (approximation par expressions régulières).
const ROLE_RX = {
  removal: /\b(destroy|exile) (up to (one|two|three) )?(another )?target (creature|permanent|nonland|artifact|enchantment|planeswalker|attacking|blocking|tapped)|\bdeals? (\d+|x|that much) damage to (any target|target (creature|planeswalker|attacking|blocking|player or planeswalker)|each (creature|opponent's creature)|up to)|target creature( an opponent controls)? gets -\d+\/-\d+|\bfights? (target|up to one target|another target)|deals damage equal to its power to (target|another target|up to one)|\bcounter target (spell|creature|noncreature|activated)|return (target|up to (one|two) target) (creature|nonland permanent|permanent)s?( an opponent controls)? to (its|their) owners?'? hands?|(each opponent|target (player|opponent)) sacrifices/i,
  draw: /\bdraws? (a|an|one|two|three|four|five|x|that many|cards equal)\b[^.]*\bcards?\b|\binvestigate\b|create (a|two) clue|look at the top [^.]{0,40}put [^.]{0,40}into your hand|exile the top [^.]{0,80}you may (play|cast)/i,
  selection: /\b(scry|surveil)\b/i,
  ramp: /\badd \{[wubrgc]\}|\badd (one|two|three) mana|search your library for (a|up to (one|two)) (basic )?(land|forest|plains|island|swamp|mountain)|create (a|two|three) treasure/i,
}

// Repères par archétype (fourchettes issues de mtg-master / mtg-skills, ajustées pour 60 cartes).
const ARCHETYPES = {
  Aggro:    { avg: [1.8, 2.8], lands: [20, 22], early: 12, top: 1,  threats: [20, 28], removal: 4,  draw: 0 },
  Tempo:    { avg: [2.0, 3.0], lands: [20, 22], early: 10, top: 2,  threats: [12, 18], removal: 6,  draw: 4 },
  Midrange: { avg: [2.5, 3.5], lands: [23, 25], early: 8,  top: 4,  threats: [14, 20], removal: 8,  draw: 4 },
  "Contrôle": { avg: [2.8, 3.8], lands: [25, 27], early: 6, top: 6, threats: [4, 8], removal: 10, draw: 6 },
  Rampe:    { avg: [3.0, 4.2], lands: [24, 27], early: 6,  top: 10, threats: [6, 10], removal: 4,  draw: 2, ramp: 8 },
  Combo:    { avg: [2.0, 3.2], lands: [18, 24], early: 8,  top: 3,  threats: [0, 60], removal: 2,  draw: 6 },
}

// Principe de chaque archétype (affiché sous les sélecteurs).
const ARCHETYPE_INFO = {
  Aggro: "Gagner vite (tours 4-6) avec beaucoup de petites créatures agressives et des dégâts directs. Courbe très basse, peu de terrains.",
  Tempo: "Poser quelques menaces efficaces tôt, puis les protéger et ralentir l'adversaire avec des sorts bon marché (contresorts, renvois en main, retraits).",
  Midrange: "Deck équilibré : des créatures solides à 2-4 manas et des retraits. Plus gros que l'aggro, plus rapide que le contrôle.",
  "Contrôle": "Survivre puis gagner tard : beaucoup de retraits, contresorts et pioche, et seulement quelques conditions de victoire puissantes.",
  Rampe: "Accélérer son mana (créatures à mana, recherche de terrains, trésors) pour jouer très tôt de grosses menaces.",
  Combo: "Assembler une combinaison de cartes précise qui gagne la partie ; le reste du deck sert à piocher, chercher et protéger les pièces.",
}

const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c])
const manaIcon = (sym) => `<img class="mana" src="https://svgs.scryfall.io/card-symbols/${sym.replace("/", "").toUpperCase()}.svg" alt="{${esc(sym)}}">`
const manaCost = (cost) => (cost || "").match(/\{[^}]+\}/g)?.map((s) => manaIcon(s.slice(1, -1))).join("") || ""

function pipsOf(cost) {
  const pips = {}
  for (const sym of (cost || "").match(/\{[^}]+\}/g) || []) {
    for (const part of sym.slice(1, -1).split("/")) if (COLORS.includes(part)) pips[part] = (pips[part] || 0) + 1
  }
  return pips
}

function binom(n, k) {
  if (k < 0 || k > n) return 0
  let r = 1
  for (let i = 1; i <= k; i++) r = (r * (n - k + i)) / i
  return r
}
// P(X = k) pour une pioche de `draw` cartes dans un deck de `n` cartes contenant `good` cartes recherchées.
const hyper = (n, good, draw, k) => (binom(good, k) * binom(n - good, draw - k)) / binom(n, draw)

export default class extends Controller {
  static values = {
    mode: String, collectionUrl: String, deck: Object, saveUrl: String, saveMethod: String,
    generateUrl: String, improveUrl: String, deckId: Number,
  }
  static targets = [
    "q", "colors", "colorMode", "type", "subtype", "cmc", "rarity", "minAvail", "legalOnly", "sort", "deckOnly",
    "grid", "info", "more", "preview", "langBtn",
    "name", "format", "saveBtn", "status", "summary", "list", "stats", "tabCount",
    "aiColors", "aiArchetype", "aiTribes", "aiSynergy", "aiLands", "aiExtra", "aiBtn", "aiResult",
    "diagArchetype", "diag", "improveGoal", "improveMax", "improveResult",
  ]

  async connect() {
    this.building = this.modeValue === "build"
    this.element.querySelectorAll("select.arch-select").forEach((sel) => this.buildArchPicker(sel))
    this.lang = localStorage.getItem("magics-lang") || "fr"
    this.updateLangBtn()
    this.selectedColors = new Set()
    this.aiColors = new Set()
    this.deck = new Map() // name -> { entry, qty, role }
    this.limit = PAGE
    this.dirty = false
    this.beforeUnload = (e) => { if (this.dirty) { e.preventDefault(); e.returnValue = "" } }
    window.addEventListener("beforeunload", this.beforeUnload)

    if (this.building) {
      this.nameTarget.value = this.deckValue.name || ""
      this.formatTarget.value = this.deckValue.format ?? "standard"
      this.strategy = this.deckValue.strategy || ""
    }

    const res = await fetch(this.collectionUrlValue, { headers: { Accept: "application/json" } })
    this.collection = await res.json()
    this.byName = new Map(this.collection.map((e) => [e.name, e]))

    for (const c of this.deckValue.cards || []) {
      let entry = this.byName.get(c.name)
      if (!entry) entry = { ...c.card, owned: 0, available: 0, used_in: [], missing: true, legalities: {} }
      this.deck.set(c.name, { entry, qty: c.quantity })
    }
    this.renderAll()
  }

  disconnect() {
    window.removeEventListener("beforeunload", this.beforeUnload)
    this.cardTip?.remove()
  }

  // ---------- Filtres et grille ----------

  toggleColor(e) {
    const c = e.currentTarget.dataset.color
    this.selectedColors.has(c) ? this.selectedColors.delete(c) : this.selectedColors.add(c)
    e.currentTarget.classList.toggle("on", this.selectedColors.has(c))
    this.filter()
  }

  resetFilters() {
    this.qTarget.value = ""
    this.subtypeTarget.value = ""
    this.typeTarget.value = this.cmcTarget.value = this.rarityTarget.value = ""
    this.minAvailTarget.value = 1
    if (this.hasDeckOnlyTarget) this.deckOnlyTarget.checked = false
    this.selectedColors.clear()
    this.colorsTarget.querySelectorAll(".color-toggle").forEach((b) => b.classList.remove("on"))
    this.filter()
  }

  filter() {
    this.limit = PAGE
    this.renderGrid()
  }

  more() {
    this.limit += PAGE
    this.renderGrid()
  }

  get format() {
    return this.building ? this.formatTarget.value : ""
  }

  filtered() {
    const q = this.qTarget.value.trim().toLowerCase()
    const sub = this.subtypeTarget.value.trim().toLowerCase()
    const type = this.typeTarget.value
    const cmc = this.cmcTarget.value
    const rarity = this.rarityTarget.value
    const minAvail = parseInt(this.minAvailTarget.value || "0", 10)
    const legalOnly = this.legalOnlyTarget.checked && this.format
    const colors = this.selectedColors
    const mode = this.colorModeTarget.value
    const deckOnly = this.hasDeckOnlyTarget && this.deckOnlyTarget.checked

    // « Mon deck » : les cartes du deck, y compris celles qui ne sont plus dans la collection.
    const source = deckOnly ? [...this.deck.values()].map((s) => s.entry) : this.collection
    const list = source.filter((e) => {
      if (deckOnly && !this.deck.has(e.name)) return false
      if (q && !`${e.name} ${e.name_fr || ""} ${e.type_line} ${e.type_line_fr || ""} ${e.oracle_text || ""} ${e.oracle_text_fr || ""}`.toLowerCase().includes(q)) return false
      if (sub && !(e.subtypes || []).some((s) => s.toLowerCase().startsWith(sub)) &&
          !`${e.type_line || ""} ${e.type_line_fr || ""}`.toLowerCase().includes(sub)) return false
      if (type && e.primary_type !== type) return false
      if (cmc !== "" && (cmc === "6" ? e.cmc < 6 : Math.floor(e.cmc) !== +cmc)) return false
      if (rarity && e.rarity !== rarity) return false
      if (!deckOnly && e.available < minAvail) return false
      if (!deckOnly && legalOnly && !["legal", "restricted"].includes(e.legalities?.[this.format])) return false
      if (colors.size) {
        const id = e.color_identity || []
        const wantC = colors.has("C")
        const wanted = [...colors].filter((c) => c !== "C")
        const isColorless = id.length === 0
        if (mode === "subset") { if (!(id.every((c) => colors.has(c)) && (!isColorless || wantC || wanted.length))) return false }
        else if (mode === "any") { if (!(id.some((c) => colors.has(c)) || (wantC && isColorless))) return false }
        else if (mode === "all") { if (!wanted.every((c) => id.includes(c)) || (wantC && !isColorless)) return false }
        else if (mode === "exact") { if (id.length !== wanted.length || !wanted.every((c) => id.includes(c))) return false }
      }
      return true
    })

    const sort = this.sortTarget.value
    const cmp = {
      name: (a, b) => this.dn(a).localeCompare(this.dn(b)),
      cmc: (a, b) => (a.primary_type === "Land") - (b.primary_type === "Land") || a.cmc - b.cmc || a.name.localeCompare(b.name),
      available: (a, b) => b.available - a.available || a.name.localeCompare(b.name),
      rarity: (a, b) => (RARITY_ORDER[b.rarity] ?? -1) - (RARITY_ORDER[a.rarity] ?? -1) || a.name.localeCompare(b.name),
    }[sort]
    return list.sort(cmp)
  }

  renderGrid() {
    if (!this.collection) return
    const list = this.filtered()
    const shown = list.slice(0, this.limit)
    const totalOwned = this.collection.filter((e) => !e.is_basic).length
    this.infoTarget.innerHTML = totalOwned === 0
      ? `<span class="warn">Ta collection est vide (seuls les terrains de base sont affichés) : importe ton CSV ManaBox depuis l'<a href="/">accueil</a>.</span>`
      : `${list.length} carte(s) correspondent · collection : ${totalOwned} cartes uniques` +
        (this.building ? " · clic : ajouter · clic droit : retirer" : "")
    this.gridTarget.innerHTML = shown.map((e) => this.tileHtml(e)).join("") ||
      `<p class="muted">Aucune carte ne correspond. ${totalOwned ? "" : "Importe d'abord ton CSV depuis l'accueil."}</p>`
    this.moreTarget.hidden = list.length <= this.limit
    this.gridTarget.querySelectorAll(".tile").forEach((el) => {
      const entry = this.byName.get(el.dataset.name) || this.deck.get(el.dataset.name)?.entry
      el.addEventListener("click", () => this.add(entry))
      el.addEventListener("contextmenu", (ev) => { ev.preventDefault(); this.remove(entry.name) })
      el.addEventListener("mouseenter", () => this.showPreview(entry))
    })
  }

  tileHtml(e) {
    const inDeck = this.deck.get(e.name)?.qty || 0
    const avail = e.is_basic ? "∞" : `${e.available}/${e.owned}`
    const usedTitle = e.used_in?.length ? ` · utilisée dans : ${e.used_in.map((d) => `${d.name} (${d.quantity})`).join(", ")}` : ""
    const img = this.dimg(e)
      ? `<img src="${esc(this.dimg(e))}" loading="lazy" alt="${esc(this.dn(e))}">`
      : `<div class="noimg">${esc(this.dn(e))}<br>${manaCost(e.mana_cost)}</div>`
    return `<div class="tile ${inDeck ? "in-deck" : ""} ${e.available ? "" : "unavailable"}" data-name="${esc(e.name)}"
              title="${esc(this.dn(e))}${this.lang === "fr" && e.name_fr ? ` (${esc(e.name)})` : ""} — dispo ${avail}${esc(usedTitle)}">
      ${img}
      <span class="badge avail" title="disponibles / possédées">${avail}</span>
      ${inDeck ? `<span class="badge indeck">${inDeck}</span>` : ""}
    </div>`
  }

  showPreview(e) {
    this.previewed = e
    this.previewFlipped = false
    this.renderPreview()
  }

  flipPreview() {
    this.previewFlipped = !this.previewFlipped
    this.renderPreview()
  }

  renderPreview() {
    const e = this.previewed
    if (!e) return
    const back = this.lang === "fr" ? e.image_fr_back || e.image_back : e.image_back
    const img = this.previewFlipped && back ? back : this.dimg(e)
    const stats = e.power != null ? `${e.power}/${e.toughness}` : e.loyalty != null ? `Loyauté ${e.loyalty}` : ""
    const usedIn = (e.used_in || []).map((d) => `${esc(d.name)} (${d.quantity})`).join(", ")
    const keywords = this.keywordDefinitions(e).map(([name, def]) =>
      `<div class="kw"><b>${esc(name)}</b>${def ? `<span>${esc(def)}</span>` : ""}</div>`).join("")

    this.previewTarget.innerHTML = `
      <div class="pv-image">
        ${img ? `<img src="${esc(img)}" alt="${esc(this.dn(e))}">` : `<div class="noimg">${esc(this.dn(e))}</div>`}
        ${back ? `<button class="btn btn-sm pv-flip" data-action="deck-builder#flipPreview">↻ Retourner</button>` : ""}
      </div>
      <div class="pv-title"><b>${esc(this.dn(e))}</b> <span>${manaCost(e.mana_cost)}</span></div>
      ${this.lang === "fr" && e.name_fr && e.name_fr !== e.name ? `<div class="small muted">${esc(e.name)}</div>` : ""}
      <div class="pv-line">${esc(this.dtype(e))}${stats ? ` · <b>${esc(stats)}</b>` : ""}</div>
      <div class="pv-line small muted">${RARITY_ONE[e.rarity] || esc(e.rarity || "")} · ${esc(e.set_name || "")}</div>
      <div class="pv-stock">
        <span>Possédées <b>${e.is_basic ? "∞" : e.owned}</b></span>
        <span>Dispo <b>${e.is_basic ? "∞" : e.available}</b></span>
        <span>Autres decks <b>${e.used || 0}</b></span>
      </div>
      ${usedIn ? `<div class="small muted">Utilisée dans : ${usedIn}</div>` : ""}
      ${keywords ? `<h4>Capacités</h4><div class="kw-list">${keywords}</div>` : ""}`
  }

  // Capacités de la carte avec leur définition : texte de rappel imprimé sur la carte en priorité,
  // sinon le dictionnaire ; puis les autres textes de rappel trouvés sur la carte.
  keywordDefinitions(e) {
    const reminders = []
    for (const line of (e.oracle_text_fr || "").split("\n")) {
      const m = line.match(/^([^(—:]{2,50}?)\s*(?:[—-]\s*[^(]*)?\(([^)]{10,})\)/)
      if (m) reminders.push({ head: m[1].trim(), text: m[2].trim(), used: false })
    }
    const out = []
    for (const kw of e.keywords || []) {
      const dict = keywordFr(kw)
      const frName = dict?.[0]
      let reminder = frName && reminders.find((r) => !r.used && norm(r.head).startsWith(norm(frName).replace(/…$/, "")))
      // Mot-clé absent du dictionnaire : on rapproche par le début du mot (Prepared / préparée, Toxic / Toxique…)
      if (!reminder && !dict) {
        const stem = norm(kw).slice(0, 5)
        reminder = reminders.find((r) => !r.used && norm(r.head).split(/\s+/).some((w) => w.startsWith(stem)))
      }
      if (reminder) reminder.used = true
      const label = this.lang === "fr" ? frName || (reminder && !dict ? reminder.head : kw) : kw
      out.push([label, reminder?.text || dict?.[1] || ""])
    }
    for (const r of reminders) if (!r.used) out.push([r.head, r.text])
    return out
  }


  // ---------- Langue (FR / EN) ----------

  dn(e) { return (this.lang === "fr" && e.name_fr) || e.name }
  dimg(e) { return (this.lang === "fr" && e.image_fr_normal) || e.image_normal }
  dtype(e) { return (this.lang === "fr" && e.type_line_fr) || e.type_line || "" }
  dtext(e) { return (this.lang === "fr" && e.oracle_text_fr) || e.oracle_text || "" }

  toggleLang() {
    this.lang = this.lang === "fr" ? "en" : "fr"
    localStorage.setItem("magics-lang", this.lang)
    this.updateLangBtn()
    this.renderAll()
    this.renderPreview()
  }

  updateLangBtn() {
    if (this.hasLangBtnTarget) this.langBtnTarget.textContent = this.lang === "fr" ? "🇫🇷 VF" : "🇬🇧 VO"
  }

  // ---------- Deck ----------

  maxFor(e) {
    return e.is_basic ? Infinity : Math.min(MAX_COPIES, e.available)
  }

  add(entry, n = 1) {
    if (!this.building) return
    const slot = this.deck.get(entry.name) || { entry, qty: 0 }
    const max = this.maxFor(entry)
    if (slot.qty + n > max) {
      this.flashStatus(entry.available < MAX_COPIES && !entry.is_basic
        ? `${this.dn(entry)} : seulement ${entry.available} exemplaire(s) disponible(s).`
        : `${this.dn(entry)} : ${MAX_COPIES} exemplaires maximum.`, true)
      return
    }
    slot.qty += n
    this.deck.set(entry.name, slot)
    this.changed()
  }

  remove(name, n = 1) {
    if (!this.building) return
    const slot = this.deck.get(name)
    if (!slot) return
    slot.qty -= n
    if (slot.qty <= 0) this.deck.delete(name)
    this.changed()
  }

  inc(e) { this.add(this.deck.get(e.currentTarget.dataset.name).entry) }
  dec(e) { this.remove(e.currentTarget.dataset.name) }

  clear() {
    if (!this.deck.size || !confirm("Vider complètement le deck ?")) return
    this.deck.clear()
    this.changed()
  }

  formatChanged() {
    this.markDirty()
    this.renderAll()
  }

  markDirty() {
    this.dirty = true
    if (this.hasStatusTarget) this.statusTarget.textContent = "Modifications non enregistrées"
  }

  changed() {
    this.markDirty()
    this.renderAll()
  }

  renderAll() {
    this.renderGrid()
    if (this.building) {
      this.renderDeck()
      this.renderStats()
    }
  }

  get total() {
    let t = 0
    for (const s of this.deck.values()) t += s.qty
    return t
  }

  computeStats() {
    const s = {
      total: 0, byType: {}, curve: [0, 0, 0, 0, 0, 0, 0, 0], creaturesCurve: [0, 0, 0, 0, 0, 0, 0, 0],
      colorCards: {}, pips: {}, sources: {}, lands: 0, spells: 0, cmcSum: 0, rarity: {}, requirements: {},
    }
    for (const { entry: e, qty } of this.deck.values()) {
      s.total += qty
      s.byType[e.primary_type] = (s.byType[e.primary_type] || 0) + qty
      s.rarity[e.rarity] = (s.rarity[e.rarity] || 0) + qty
      if (e.primary_type === "Land") {
        s.lands += qty
        for (const c of e.color_identity || []) s.sources[c] = (s.sources[c] || 0) + qty
        continue
      }
      s.spells += qty
      s.cmcSum += e.cmc * qty
      const slot = Math.min(7, Math.floor(e.cmc))
      s.curve[slot] += qty
      if (e.primary_type === "Creature") s.creaturesCurve[slot] += qty
      for (const c of e.colors?.length ? e.colors : ["C"]) s.colorCards[c] = (s.colorCards[c] || 0) + qty
      const pips = pipsOf(e.mana_cost)
      for (const [c, n] of Object.entries(pips)) {
        s.pips[c] = (s.pips[c] || 0) + n * qty
        const need = karstenSources(n, Math.round(e.cmc))
        if (!s.requirements[c] || need > s.requirements[c].need) s.requirements[c] = { need, card: this.dn(e) }
      }
    }
    s.avgCmc = s.spells ? s.cmcSum / s.spells : 0
    // Repère de terrains : 24 pour un coût moyen de 3, ±1 par point d'écart (borné 20-27).
    s.suggestedLands = s.spells ? Math.max(20, Math.min(27, 24 + Math.max(-2, Math.min(2, Math.round(s.avgCmc - 3))))) : 24
    return s
  }

  renderDeck() {
    const s = this.computeStats()
    this.tabCountTarget.textContent = `${s.total}/${DECK_SIZE}`
    this.tabCountTarget.className = s.total === DECK_SIZE ? "ok" : s.total > DECK_SIZE ? "bad" : ""

    const typeChips = TYPE_ORDER.filter((t) => s.byType[t])
      .map((t) => `<span class="chip">${TYPES[t]} <b>${s.byType[t]}</b></span>`).join("")
    const colorChips = [...COLORS, "C"].filter((c) => s.colorCards[c])
      .map((c) => `<span class="chip">${manaIcon(c)} <b>${s.colorCards[c]}</b></span>`).join("")
    const pct = Math.min(100, (s.total / DECK_SIZE) * 100)
    this.summaryTarget.innerHTML = `
      <div class="count-line">
        <span class="big ${s.total === DECK_SIZE ? "ok" : s.total > DECK_SIZE ? "bad" : ""}">${s.total}</span>
        <span class="muted">/ ${DECK_SIZE} cartes${s.total < DECK_SIZE ? ` · il en manque ${DECK_SIZE - s.total}` : s.total > DECK_SIZE ? ` · ${s.total - DECK_SIZE} de trop` : " ✓"}</span>
      </div>
      <div class="progress"><div style="width:${pct}%"></div></div>
      <div class="chips">${typeChips || '<span class="muted small">Clique sur une carte pour l\'ajouter.</span>'}</div>
      <div class="chips">${colorChips}</div>
      <div class="small muted">Terrains : <b>${s.lands}</b> (repère ≈ ${s.suggestedLands}) · coût moyen des sorts : <b>${s.avgCmc.toFixed(2)}</b></div>
      ${this.curveHtml(s, true)}`

    const groups = {}
    for (const slot of this.deck.values()) (groups[slot.entry.primary_type] ||= []).push(slot)
    this.listTarget.innerHTML = TYPE_ORDER.filter((t) => groups[t]).map((t) => {
      const rows = groups[t].sort((a, b) => a.entry.cmc - b.entry.cmc || this.dn(a.entry).localeCompare(this.dn(b.entry)))
      const n = rows.reduce((acc, r) => acc + r.qty, 0)
      return `<h4>${TYPES[t]} <span class="muted">(${n})</span></h4>` + rows.map(({ entry: e, qty, role }) => {
        const over = !e.is_basic && qty > e.available
        return `<div class="deck-row ${e.missing || over ? "warn-row" : ""}" data-name="${esc(e.name)}">
          <button class="qty-btn" data-action="deck-builder#dec" data-name="${esc(e.name)}">−</button>
          <span class="qty">${qty}</span>
          <button class="qty-btn" data-action="deck-builder#inc" data-name="${esc(e.name)}">+</button>
          <span class="row-name" title="${esc(this.dtext(e))}">${esc(this.dn(e))}${role ? `<small>${esc(role)}</small>` : ""}
            ${e.missing ? '<small class="bad">absente de la collection</small>' : over ? `<small class="bad">seulement ${e.available} dispo</small>` : ""}</span>
          <span class="cost">${manaCost(e.mana_cost)}</span>
        </div>`
      }).join("")
    }).join("") || ""

    this.listTarget.querySelectorAll(".deck-row").forEach((row) => {
      const e = this.deck.get(row.dataset.name)?.entry
      if (e) row.addEventListener("mouseenter", () => this.showPreview(e))
    })
  }

  curveHtml(s, compact = false) {
    const max = Math.max(1, ...s.curve)
    const bars = s.curve.map((n, i) => `
      <div class="bar-col" title="${n} sort(s) à ${i}${i === 7 ? "+" : ""} mana (${s.creaturesCurve[i]} créature(s))">
        <span class="bar-n">${n || ""}</span>
        <div class="bar"><div class="bar-fill" style="height:${(n / max) * 100}%"><div class="bar-crea" style="height:${n ? (s.creaturesCurve[i] / n) * 100 : 0}%"></div></div></div>
        <span class="bar-label">${i === 7 ? "7+" : i}</span>
      </div>`).join("")
    return `<div class="curve ${compact ? "compact" : ""}">${bars}</div>
      <div class="legend small muted"><span class="sw sw-crea"></span> créatures <span class="sw sw-other"></span> autres sorts</div>`
  }

  renderStats() {
    const s = this.computeStats()
    this.renderDiag(s)
    const n = s.total
    const handLands = n >= 7 ? [0, 1, 2, 3, 4, 5, 6, 7].map((k) => hyper(n, s.lands, 7, k)) : []
    const good = handLands.slice(2, 5).reduce((a, b) => a + b, 0)
    const pct = (x) => `${(x * 100).toFixed(0)} %`

    const colorRows = COLORS.filter((c) => s.pips[c] || s.sources[c]).map((c) => {
      const req = s.requirements[c]
      const have = s.sources[c] || 0
      const ok = !req || have >= req.need
      const close = req && have >= req.need - 2
      return `<tr>
        <td>${manaIcon(c)} ${COLOR_FR[c]}</td>
        <td>${s.colorCards[c] || 0}</td><td>${s.pips[c] || 0}</td>
        <td><b>${have}</b></td>
        <td class="${ok ? "ok" : close ? "warnc" : "bad"}">${req ? `${req.need} <small class="muted" title="carte la plus exigeante">(${esc(req.card)})</small>` : "-"}</td>
      </tr>`
    }).join("")

    const rarity = ["common", "uncommon", "rare", "mythic"].filter((r) => s.rarity[r])
      .map((r) => `<span class="chip rarity-${r}">${RARITY_FR[r]} <b>${s.rarity[r]}</b></span>`).join("")

    this.statsTarget.innerHTML = `
      <h4>Courbe de mana</h4>${this.curveHtml(s)}
      <h4>Terrains</h4>
      <p>${s.lands} terrains pour ${s.spells} sorts · coût moyen ${s.avgCmc.toFixed(2)} → repère <b>${s.suggestedLands}</b> terrains
        ${s.lands && Math.abs(s.lands - s.suggestedLands) >= 2 ? `<span class="warnc">(écart de ${s.lands - s.suggestedLands})</span>` : ""}</p>
      ${handLands.length ? `<p class="small">Main de départ (7 cartes) : <b>${pct(good)}</b> de chances d'avoir 2 à 4 terrains
        · 0-1 terrain : ${pct(handLands[0] + handLands[1])} · 5+ : ${pct(handLands.slice(5).reduce((a, b) => a + b, 0))}</p>` : ""}
      <h4>Couleurs et sources de mana</h4>
      ${colorRows ? `<table class="stats-table"><thead><tr><th>Couleur</th><th>Sorts</th><th>Symboles</th><th>Sources</th><th>Conseillé</th></tr></thead>
        <tbody>${colorRows}</tbody></table>
        <p class="small muted">« Conseillé » : sources nécessaires (tableau de Frank Karsten) pour lancer à temps la carte la plus exigeante de chaque couleur.
        Un terrain bicolore compte pour ses deux couleurs.</p>` : '<p class="muted small">Ajoute des cartes pour voir l\'analyse.</p>'}
      <h4>Types</h4>
      <div class="chips">${TYPE_ORDER.filter((t) => s.byType[t]).map((t) => `<span class="chip">${TYPES[t]} <b>${s.byType[t]}</b></span>`).join("")}</div>
      <h4>Rareté</h4><div class="chips">${rarity}</div>
      ${this.strategy ? `<h4>Stratégie</h4><p class="prewrap small">${esc(this.strategy)}</p>` : ""}`
  }

  tab(e) {
    const name = e.currentTarget.dataset.tab
    this.element.querySelectorAll(".tab").forEach((t) => t.classList.toggle("active", t.dataset.tab === name))
    this.element.querySelectorAll("[data-tab-panel]").forEach((p) => (p.hidden = p.dataset.tabPanel !== name))
  }

  // ---------- Enregistrement ----------

  async save() {
    const name = this.nameTarget.value.trim()
    if (!name) { this.flashStatus("Donne un nom au deck.", true); this.nameTarget.focus(); return }
    const missing = [...this.deck.values()].filter((s) => s.entry.missing)
    if (missing.length && !confirm(`${missing.length} carte(s) ne sont plus dans ta collection. Enregistrer quand même ?`)) return

    this.saveBtnTarget.disabled = true
    try {
      const res = await fetch(this.saveUrlValue, {
        method: this.saveMethodValue,
        headers: { "Content-Type": "application/json", Accept: "application/json", "X-CSRF-Token": this.csrf },
        body: JSON.stringify({
          deck: {
            name, format: this.formatTarget.value, strategy: this.strategy,
            cards: [...this.deck.values()].map((s) => ({ scryfall_id: s.entry.scryfall_id, quantity: s.qty })),
          },
        }),
      })
      const data = await res.json()
      if (!res.ok) throw new Error(data.error || "Erreur d'enregistrement")
      this.dirty = false
      this.flashStatus(data.message)
      if (this.saveMethodValue === "POST") {
        // Le deck existe désormais : on passe en mode édition (URL et méthode).
        this.saveUrlValue = data.url.replace(/\/edit$/, "")
        this.saveMethodValue = "PATCH"
        this.deckIdValue = data.id
        history.replaceState({}, "", data.url)
      }
    } catch (err) {
      this.flashStatus(err.message, true)
    } finally {
      this.saveBtnTarget.disabled = false
    }
  }

  flashStatus(msg, error = false) {
    if (!this.hasStatusTarget) return
    this.statusTarget.textContent = msg
    this.statusTarget.classList.toggle("bad", error)
  }

  get csrf() {
    return document.querySelector('meta[name="csrf-token"]')?.content
  }

  // ---------- Diagnostic ----------

  roleOf(e) {
    if (!e._roles) {
      const text = e.oracle_text || ""
      e._roles = e.primary_type === "Land" ? {} : Object.fromEntries(Object.entries(ROLE_RX).map(([k, rx]) => [k, rx.test(text)]))
    }
    return e._roles
  }

  computeDiagnostics(s) {
    const c = { removal: 0, draw: 0, selection: 0, ramp: 0, threats: 0, creatures: 0, early: 0, top: 0 }
    for (const { entry: e, qty } of this.deck.values()) {
      if (e.primary_type === "Land") continue
      const r = this.roleOf(e)
      for (const k of ["removal", "draw", "selection", "ramp"]) if (r[k]) c[k] += qty
      if (e.primary_type === "Creature") c.creatures += qty
      if (["Creature", "Planeswalker"].includes(e.primary_type) || /Vehicle/.test(e.type_line || "")) c.threats += qty
      if (e.cmc <= 2) c.early += qty
      if (e.cmc >= 6) c.top += qty
    }
    const chosen = this.hasDiagArchetypeTarget ? this.diagArchetypeTarget.value : ""
    const inferred = c.ramp >= 8 ? "Rampe"
      : c.creatures >= 20 && s.avgCmc <= 2.8 ? "Aggro"
      : c.creatures <= 10 && c.removal >= 10 ? "Contrôle"
      : s.avgCmc <= 3.0 && c.draw + c.selection >= 6 && c.creatures <= 18 ? "Tempo"
      : "Midrange"
    const archetype = chosen || inferred
    const t = ARCHETYPES[archetype]
    const fmt = (x) => x.toFixed(2).replace(".", ",")
    const range = (v, [lo, hi]) => (v < lo ? "low" : v > hi ? "high" : "ok")
    const rows = []
    const add = (label, value, target, status, hint) => rows.push({ label, value, target, status, hint })

    add("Total", s.total, "60", s.total === 60 ? "ok" : "bad", s.total < 60 ? `il manque ${60 - s.total} carte(s)` : s.total > 60 ? `${s.total - 60} carte(s) de trop` : "")
    const avgSt = range(s.avgCmc, t.avg)
    add("Coût moyen des sorts", fmt(s.avgCmc), `${fmt(t.avg[0])} – ${fmt(t.avg[1])}`, avgSt === "ok" ? "ok" : "warn",
      avgSt === "high" ? "deck trop lourd pour l'archétype" : avgSt === "low" ? "courbe très basse : vérifie la puissance en fin de partie" : "")
    const landSt = range(s.lands, t.lands)
    add("Terrains", s.lands, `${t.lands[0]} – ${t.lands[1]}`, landSt === "ok" ? "ok" : "warn",
      landSt === "low" ? "risque de manquer de terrains" : landSt === "high" ? "risque d'engorgement (trop de terrains)" : "")
    add("Jeux à 2 manas ou moins", c.early, `≥ ${t.early}`, c.early >= t.early ? "ok" : "warn", c.early < t.early ? "début de partie trop faible" : "")
    add("Cartes à 6 manas ou plus", c.top, `≤ ${t.top}`, c.top <= t.top ? "ok" : "warn", c.top > t.top ? "fin de courbe trop chargée" : "")
    const thrSt = range(c.threats, t.threats)
    add(archetype === "Contrôle" ? "Menaces / conditions de victoire" : "Menaces (créatures, planeswalkers)", c.threats,
      `${t.threats[0]} – ${t.threats[1]}`, thrSt === "ok" ? "ok" : "warn",
      thrSt === "low" ? "pas assez de menaces" : thrSt === "high" ? "beaucoup de menaces, peu de place pour l'interaction" : "")
    add("Retraits / interaction", c.removal, `≥ ${t.removal}`, c.removal >= t.removal ? "ok" : "warn", c.removal < t.removal ? "pas assez de réponses aux menaces adverses" : "")
    if (t.draw) add("Pioche / avantage de cartes", c.draw, `≥ ${t.draw}`, c.draw >= t.draw ? "ok" : "warn", c.draw < t.draw ? "risque de tomber à court de cartes" : "")
    if (c.selection) add("Sélection (regard, surveillance)", c.selection, "—", "info", "")
    if (t.ramp) add("Accélération de mana", c.ramp, `≥ ${t.ramp}`, c.ramp >= t.ramp ? "ok" : "warn", c.ramp < t.ramp ? "pas assez d'accélérateurs pour une rampe" : "")
    const short = Object.entries(s.requirements).filter(([col, r]) => (s.sources[col] || 0) < r.need)
    if (Object.keys(s.requirements).length) {
      add("Sources de couleur", short.length ? short.map(([col, r]) => `${COLOR_FR[col]} ${s.sources[col] || 0}/${r.need}`).join(", ") : "suffisantes",
        "Karsten", short.length ? "warn" : "ok", short.length ? "certaines cartes seront souvent bloquées" : "")
    }
    return { archetype, inferred: !chosen, counts: c, rows }
  }

  renderDiag(s) {
    if (!this.hasDiagTarget) return
    if (!s.total) { this.diagTarget.innerHTML = '<p class="muted small">Ajoute des cartes pour voir le diagnostic.</p>'; return }
    const d = this.computeDiagnostics(s)
    this.lastDiag = d
    const icon = { ok: '<span class="ok">✓</span>', warn: '<span class="warnc">⚠</span>', bad: '<span class="bad">✗</span>', info: '<span class="muted">·</span>' }
    this.diagTarget.innerHTML = `
      ${d.inferred ? `<p class="archetype-info">${esc(d.archetype)} : ${esc(ARCHETYPE_INFO[d.archetype] || "")}</p>` : ""}
      <p class="small muted">Repères pour un deck <b>${esc(d.archetype)}</b>${d.inferred ? " (archétype déduit du deck)" : ""}.</p>
      <table class="stats-table diag-table"><tbody>
        ${d.rows.map((r) => `<tr class="diag-${r.status}"><td>${icon[r.status]}</td><td>${esc(r.label)}${r.hint ? `<small>${esc(r.hint)}</small>` : ""}</td>
          <td><b>${esc(String(r.value))}</b></td><td class="muted">${esc(r.target)}</td></tr>`).join("")}
      </tbody></table>
      <p class="small muted">Retraits, pioche et accélération sont détectés automatiquement à partir du texte des cartes : c'est une estimation.</p>`
  }

  // Lignes du diagnostic envoyées à Claude pour l'amélioration.
  diagnosticLines() {
    const d = this.computeDiagnostics(this.computeStats())
    return [`Archétype ${d.inferred ? "déduit" : "choisi"} : ${d.archetype}`,
      ...d.rows.map((r) => `${r.status === "ok" ? "✓" : r.status === "info" ? "·" : "⚠"} ${r.label} : ${r.value} (repère ${r.target})${r.hint ? ` — ${r.hint}` : ""}`)]
  }

  // Remplace un <select> d'archétype par une liste déroulante avec la description de chaque option.
  // Le <select> reste dans la page (caché) et garde la valeur : le reste du code le lit comme avant.
  buildArchPicker(sel) {
    sel.hidden = true
    const emptyDesc = sel.dataset.emptyDesc || ""
    const desc = (opt) => (opt.value ? ARCHETYPE_INFO[opt.value] || "" : emptyDesc)
    const picker = document.createElement("div")
    picker.className = "arch-picker"
    const render = () => {
      const current = sel.selectedOptions[0]
      picker.innerHTML = `
        <button type="button" class="arch-current"><span><b>${esc(current.text)}</b><small>${esc(desc(current))}</small></span><i>▾</i></button>
        <div class="arch-list" hidden>
          ${[...sel.options].map((o) => `<button type="button" class="arch-opt ${o.selected ? "on" : ""}" data-value="${esc(o.value)}">
            <b>${esc(o.text)}</b><small>${esc(desc(o))}</small></button>`).join("")}
        </div>`
      const list = picker.querySelector(".arch-list")
      picker.querySelector(".arch-current").addEventListener("click", () => (list.hidden = !list.hidden))
      list.querySelectorAll(".arch-opt").forEach((b) => b.addEventListener("click", () => {
        sel.value = b.dataset.value
        sel.dispatchEvent(new Event("change", { bubbles: true }))
        render()
      }))
    }
    render()
    sel.after(picker)
    // fermer la liste en cliquant ailleurs
    document.addEventListener("click", (ev) => {
      if (!picker.contains(ev.target)) picker.querySelector(".arch-list").hidden = true
    })
  }

  // ---------- Amélioration par Claude ----------

  async improve() {
    if (this.total === 0) { this.improveResultTarget.innerHTML = '<p class="bad">Le deck est vide.</p>'; return }
    const d = this.computeDiagnostics(this.computeStats())
    const body = {
      cards: [...this.deck.values()].map((s) => ({ name: s.entry.name, quantity: s.qty })),
      format: this.formatTarget.value, archetype: d.archetype, diagnostics: this.diagnosticLines(),
      goal: this.improveGoalTarget.value, max_swaps: this.improveMaxTarget.value,
      deck_id: this.deckIdValue || null,
    }
    this.aiBtnTargets.forEach((b) => (b.disabled = true))
    const started = Date.now()
    const tick = () => {
      this.improveResultTarget.innerHTML = `<div class="loading"><span class="spinner"></span> Claude analyse ton deck… ${Math.round((Date.now() - started) / 1000)}s</div>`
    }
    tick()
    const timer = setInterval(tick, 1000)
    try {
      const res = await fetch(this.improveUrlValue, {
        method: "POST",
        headers: { "Content-Type": "application/json", Accept: "application/json", "X-CSRF-Token": this.csrf },
        body: JSON.stringify(body),
      })
      const data = await res.json()
      if (!res.ok) throw new Error(data.error || "Erreur")
      this.swaps = data.swaps.map((sw) => ({ ...sw, state: "pending" }))
      this.improveData = data
      this.renderImprove()
    } catch (err) {
      this.improveResultTarget.innerHTML = `<p class="bad">${esc(err.message)}</p>`
    } finally {
      clearInterval(timer)
      this.aiBtnTargets.forEach((b) => (b.disabled = false))
    }
  }

  swapLabel(name, fr) {
    return esc(this.lang === "fr" && fr ? fr : name)
  }

  renderImprove() {
    const data = this.improveData
    const rows = this.swaps.map((sw, i) => `
      <div class="swap swap-${sw.state}">
        <div class="swap-cards">
          ${sw.remove ? `<span class="swap-out" data-card="${esc(sw.remove)}">−${sw.remove_quantity} ${this.swapLabel(sw.remove, sw.remove_fr)}</span>` : ""}
          ${sw.add ? `<span class="swap-in" data-card="${esc(sw.add)}">+${sw.add_quantity} ${this.swapLabel(sw.add, sw.add_fr)}</span>` : ""}
        </div>
        <p class="small">${esc(sw.reason || "")}</p>
        ${sw.state === "pending"
          ? `<div class="row"><button class="btn btn-sm btn-primary" data-action="deck-builder#applySwap" data-index="${i}">Appliquer</button>
             <button class="btn btn-sm btn-ghost" data-action="deck-builder#skipSwap" data-index="${i}">Ignorer</button></div>`
          : `<span class="small ${sw.state === "applied" ? "ok" : sw.state === "failed" ? "bad" : "muted"}">${
              sw.state === "applied" ? "✓ appliqué" : sw.state === "failed" ? `✗ ${esc(sw.error)}` : "ignoré"}</span>`}
      </div>`).join("")
    const pending = this.swaps.some((sw) => sw.state === "pending")
    const warnings = (data.warnings || []).map((w) => `<li>${esc(w)}</li>`).join("")
    const via = data.backend === "api" ? "API Anthropic" : "Claude Code"
    this.improveResultTarget.innerHTML = `
      <div class="ai-result">
        <h4>Bilan</h4><p class="prewrap small">${esc(data.assessment || "")}</p>
        <h4>Échanges proposés (${this.swaps.length})</h4>
        ${rows || '<p class="small">Aucun échange : Claude estime que le deck est déjà bien construit avec tes cartes.</p>'}
        ${pending && this.swaps.length > 1 ? `<button class="btn" data-action="deck-builder#applyAllSwaps">Tout appliquer</button>` : ""}
        ${warnings ? `<h4>Ignorés</h4><ul class="small">${warnings}</ul>` : ""}
        <p class="small muted">Via ${via}. Survole un nom de carte pour la voir. Pense à enregistrer le deck après avoir appliqué les échanges.</p>
      </div>`
    this.hideCardTip()
    this.improveResultTarget.querySelectorAll("[data-card]").forEach((el) => {
      el.addEventListener("mouseenter", () => this.showCardTip(el))
      el.addEventListener("mouseleave", () => this.hideCardTip())
    })
  }

  // Infobulle avec l'image de la carte, affichée à gauche du panneau du deck, à hauteur du nom survolé.
  showCardTip(el) {
    const name = el.dataset.card
    const entry = this.byName.get(name) || this.deck.get(name)?.entry
    if (!entry || !this.dimg(entry)) return
    if (!this.cardTip) {
      this.cardTip = document.createElement("div")
      this.cardTip.className = "card-tip"
      document.body.appendChild(this.cardTip)
    }
    const owned = entry.is_basic ? "∞" : `${entry.available} dispo / ${entry.owned} possédée(s)`
    const inDeck = this.deck.get(entry.name)?.qty || 0
    this.cardTip.innerHTML = `<img src="${esc(this.dimg(entry))}" alt="${esc(this.dn(entry))}">
      <div class="small">${esc(this.dn(entry))} · ${owned} · dans le deck : ${inDeck}</div>`
    const panel = this.element.querySelector(".deck-panel").getBoundingClientRect()
    const r = el.getBoundingClientRect()
    const width = 280, height = 420
    this.cardTip.style.left = `${Math.max(8, panel.left - width - 14)}px`
    this.cardTip.style.top = `${Math.min(Math.max(8, r.top - 60), window.innerHeight - height - 8)}px`
    this.cardTip.classList.toggle("tip-out", el.classList.contains("swap-out"))
    this.cardTip.hidden = false
  }

  hideCardTip() {
    if (this.cardTip) this.cardTip.hidden = true
  }

  applySwap(e) {
    this.doSwap(this.swaps[+e.currentTarget.dataset.index])
    this.renderImprove()
  }

  skipSwap(e) {
    this.swaps[+e.currentTarget.dataset.index].state = "skipped"
    this.renderImprove()
  }

  applyAllSwaps() {
    for (const sw of this.swaps) if (sw.state === "pending") this.doSwap(sw)
    this.renderImprove()
  }

  doSwap(sw) {
    const outSlot = sw.remove && this.deck.get(sw.remove)
    const inEntry = sw.add && (this.byName.get(sw.add) || this.deck.get(sw.add)?.entry)
    if (sw.remove && (!outSlot || outSlot.qty < sw.remove_quantity)) return Object.assign(sw, { state: "failed", error: "carte à retirer absente du deck" })
    if (sw.add && !inEntry) return Object.assign(sw, { state: "failed", error: "carte à ajouter introuvable" })
    if (inEntry && (this.deck.get(inEntry.name)?.qty || 0) + sw.add_quantity > this.maxFor(inEntry)) {
      return Object.assign(sw, { state: "failed", error: "limite d'exemplaires atteinte" })
    }
    if (outSlot) {
      outSlot.qty -= sw.remove_quantity
      if (outSlot.qty <= 0) this.deck.delete(sw.remove)
    }
    if (inEntry) {
      const slot = this.deck.get(inEntry.name) || { entry: inEntry, qty: 0 }
      slot.qty += sw.add_quantity
      slot.role = "Ajout proposé par Claude"
      this.deck.set(inEntry.name, slot)
    }
    sw.state = "applied"
    this.changed()
  }

  // ---------- Claude ----------

  toggleAiColor(e) {
    const c = e.currentTarget.dataset.color
    this.aiColors.has(c) ? this.aiColors.delete(c) : this.aiColors.add(c)
    e.currentTarget.classList.toggle("on", this.aiColors.has(c))
  }

  async generate(e) {
    const mode = e.currentTarget.dataset.mode
    if (mode === "complete" && this.total === 0) { this.aiResultTarget.innerHTML = '<p class="bad">Ajoute d\'abord quelques cartes à ton deck.</p>'; return }
    if (mode === "complete" && this.total >= DECK_SIZE) { this.aiResultTarget.innerHTML = '<p class="bad">Ton deck a déjà 60 cartes.</p>'; return }
    if (mode === "full" && this.total > 0 && !confirm("Remplacer le deck actuel par un deck généré ?")) return

    const locked = mode === "complete" ? [...this.deck.values()].map((s) => ({ name: s.entry.name, quantity: s.qty })) : []
    const body = {
      colors: [...this.aiColors], archetype: this.aiArchetypeTarget.value, tribes: this.aiTribesTarget.value,
      synergy: this.aiSynergyTarget.value, land_count: this.aiLandsTarget.value, extra: this.aiExtraTarget.value,
      format: this.formatTarget.value, deck_id: this.hasDeckIdValue && this.deckIdValue ? this.deckIdValue : null, locked,
    }

    this.aiBtnTargets.forEach((b) => (b.disabled = true))
    const started = Date.now()
    const tick = () => {
      const sec = Math.round((Date.now() - started) / 1000)
      this.aiResultTarget.innerHTML = `<div class="loading"><span class="spinner"></span> Claude construit ton deck… ${sec}s
        <div class="small muted">Analyse de ta collection disponible : compte 1 à 3 minutes.</div></div>`
    }
    tick()
    const timer = setInterval(tick, 1000)
    try {
      const res = await fetch(this.generateUrlValue, {
        method: "POST",
        headers: { "Content-Type": "application/json", Accept: "application/json", "X-CSRF-Token": this.csrf },
        body: JSON.stringify(body),
      })
      const data = await res.json()
      if (!res.ok) throw new Error(data.error || "Erreur de génération")
      this.applyGenerated(data, mode)
    } catch (err) {
      this.aiResultTarget.innerHTML = `<p class="bad">${esc(err.message)}</p>`
    } finally {
      clearInterval(timer)
      this.aiBtnTargets.forEach((b) => (b.disabled = false))
    }
  }

  applyGenerated(data, mode) {
    this.deck.clear()
    for (const c of data.cards) {
      const entry = this.byName.get(c.name)
      if (entry) this.deck.set(c.name, { entry, qty: c.quantity, role: c.role })
    }
    if (mode === "full" || !this.nameTarget.value.trim() || this.nameTarget.value === "Nouveau deck") {
      this.nameTarget.value = data.deck_name || this.nameTarget.value
    }
    this.strategy = data.strategy || ""
    this.changed()

    const warnings = (data.warnings || []).map((w) => `<li>${esc(w)}</li>`).join("")
    const via = data.backend === "api" ? "API Anthropic" : "Claude Code"
    const tokens = data.usage ? `<p class="small muted">Via ${via} · tokens : ${data.usage.input_tokens} en entrée, ${data.usage.output_tokens} en sortie.</p>` : ""
    this.aiResultTarget.innerHTML = `
      <div class="ai-result">
        <h4>${esc(data.deck_name || "Deck généré")}</h4>
        <p class="prewrap">${esc(data.strategy || "")}</p>
        ${data.notes ? `<h4>Conseils</h4><p class="prewrap small">${esc(data.notes)}</p>` : ""}
        ${warnings ? `<h4>Ajustements</h4><ul class="small">${warnings}</ul>` : ""}
        <p class="small"><b>Le deck a été chargé dans l'onglet Deck.</b> Vérifie-le, ajuste-le, puis clique sur « Enregistrer ».</p>
        ${tokens}
      </div>`
  }
}
