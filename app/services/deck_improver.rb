# Propose des échanges de cartes pour améliorer un deck, à partir des cartes encore disponibles.
#
#   DeckImprover.new(cards: [{ name: "Opt", quantity: 4 }, ...], format: "standard", archetype: "Tempo",
#                    diagnostics: ["⚠ Coût moyen 3,4 (repère 2,0-3,0)"], goal: "plus agressif", deck_id: 3).call
#   # => { assessment:, swaps: [{ remove:, remove_quantity:, add:, add_quantity:, reason: }], warnings:, usage: }
#
# Chaque échange est vérifié : carte retirée présente dans le deck, carte ajoutée disponible, 4 exemplaires max.
class DeckImprover
  include DeckAi
  Error = ClaudeRunner::Error

  OUTPUT_SCHEMA = {
    type: "object",
    additionalProperties: false,
    required: %w[assessment swaps],
    properties: {
      assessment: { type: "string", description: "Bilan du deck en 2 à 5 phrases, en français : forces, faiblesses" },
      swaps: {
        type: "array",
        description: "Échanges proposés, du plus important au moins important",
        items: {
          type: "object",
          additionalProperties: false,
          required: %w[remove remove_quantity add add_quantity reason],
          properties: {
            remove: { type: "string", description: "Nom anglais exact d'une carte du deck à retirer (vide si ajout seul)" },
            remove_quantity: { type: "integer" },
            add: { type: "string", description: "Nom anglais exact d'une carte de la réserve à ajouter (vide si retrait seul)" },
            add_quantity: { type: "integer" },
            reason: { type: "string", description: "Pourquoi cet échange améliore le deck, en une ou deux phrases" }
          }
        }
      }
    }
  }.freeze

  SYSTEM_PROMPT = <<~PROMPT.freeze
    Tu es un excellent deckbuilder de Magic: The Gathering Arena. On te donne un deck de 60 cartes, un diagnostic
    automatique et la réserve des cartes encore disponibles dans la collection du joueur. Tu proposes des
    échanges de cartes qui améliorent concrètement le deck.

    Règles impératives :
    - Les cartes ajoutées viennent UNIQUEMENT de la réserve, avec leur nom anglais exact, sans dépasser leur « dispo ».
    - Les cartes retirées sont dans le deck, dans la limite de la quantité présente.
    - Maximum #{DeckAi::MAX_COPIES} exemplaires d'une même carte dans le deck, sauf les terrains de base (illimités).
    - Chaque échange garde le nombre de cartes : remove_quantity = add_quantity. Exception : si le deck n'a pas
      #{DeckAi::DECK_SIZE} cartes, des ajouts seuls (remove vide) ou retraits seuls (add vide) peuvent ramener le total à #{DeckAi::DECK_SIZE}.
    - Ne propose un échange que s'il apporte un vrai gain ; aucun échange si le deck est déjà optimal avec ces cartes.

    #{DeckAi::SYNERGY_PRINCIPLES.gsub(/^/, '    ').strip}

    Priorités :
    1. Corriger les points ⚠ du diagnostic (nombre de terrains, courbe, sources de couleur, retraits, pioche…).
       Corriger aussi un déséquilibre de synergie : trop d'activateurs pour trop peu de récompenses, ou des
       éphémères/rituels qui ne servent pas le plan.
    2. Renforcer le plan de jeu et les synergies du deck (tribu, mécanique centrale) ; respecter l'objectif du joueur.
    3. Remplacer les cartes faibles ou trop situationnelles par de meilleures options de la réserve.
    4. Consolider : 4 exemplaires des meilleures cartes plutôt que des cartes à 1 exemplaire.
    Rédige le bilan et les raisons en français.
    Dans tous les textes, cite les cartes par leur nom anglais exact (l'application affiche automatiquement le nom français).
  PROMPT

  def initialize(cards:, format: nil, archetype: nil, diagnostics: [], goal: nil, deck_id: nil, max_swaps: 6, profile:)
    @cards = Array(cards).map { |c| { name: (c[:name] || c["name"]).to_s, quantity: (c[:quantity] || c["quantity"]).to_i } }
                         .select { |c| c[:name].present? && c[:quantity].positive? }
    @format = format.presence
    @archetype = archetype.presence
    @diagnostics = Array(diagnostics).map(&:to_s).reject(&:blank?)
    @goal = goal.to_s.strip
    @max_swaps = max_swaps.to_i.clamp(1, 12)
    @index = CollectionIndex.new(profile: profile, exclude_deck_id: deck_id)
  end

  def call
    raise Error, "Le deck est vide." if @cards.empty?
    deck = @cards.filter_map { |c| (e = find_card(c[:name])) && [e, c[:quantity]] }
    data, usage = ClaudeRunner.new.call(system: SYSTEM_PROMPT, prompt: user_prompt(deck), schema: OUTPUT_SCHEMA)
    validate(data, deck).merge(assessment: data["assessment"], usage: usage, backend: usage[:backend])
  end

  private

  def deck_colors(deck)
    colors_needed(deck.map(&:first))
  end

  # Cartes disponibles dans les couleurs du deck (et légales dans le format), hors exemplaires déjà dans le deck.
  def build_pool(deck)
    in_deck = deck.to_h { |e, q| [e.name, q] }
    colors = deck_colors(deck)
    @index.entries.filter_map do |e|
      extra = e.is_basic ? DeckAi::DECK_SIZE : e.available - in_deck[e.name].to_i
      next if extra <= 0
      next if !e.is_basic && in_deck[e.name].to_i >= DeckAi::MAX_COPIES
      next if @format && !%w[legal restricted].include?(e.legalities.to_h[@format])
      next unless fits_colors?(e, colors)
      [e, extra]
    end
  end

  def user_prompt(deck)
    total = deck.sum { |_, q| q }
    pool = build_pool(deck)
    infos = []
    infos << "Format : #{Card::ARENA_FORMATS[@format] || @format}" if @format
    infos << "Archétype visé : #{@archetype}" if @archetype
    infos << "Objectif du joueur : #{@goal}" if @goal.present?
    infos << "Nombre d'échanges : #{@max_swaps} au maximum"

    <<~TXT
      ## Contexte
      #{infos.map { |i| "- #{i}" }.join("\n")}

      ## Deck actuel (#{total} cartes)
      Format : quantité x Nom | coût | type | rareté | F/E | texte
      #{deck.map { |e, q| "#{q}x #{pool_line(e, nil).sub(/ \| [^|]*\z/, '')}" }.join("\n")}

      ## Diagnostic automatique
      #{@diagnostics.any? ? @diagnostics.map { |d| "- #{d}" }.join("\n") : "- (aucun)"}

      ## Réserve disponible (#{pool.size} cartes, dans les couleurs du deck)
      Format : Nom | coût | type | rareté | F/E | texte | dispo (exemplaires ajoutables)
      #{pool.map { |e, avail| pool_line(e, avail) }.join("\n")}
    TXT
  end

  def validate(data, deck)
    in_deck = deck.to_h { |e, q| [e.name, q] }
    warnings = []
    swaps = Array(data["swaps"]).first(@max_swaps).filter_map do |s|
      out_card = s["remove"].present? ? find_card(s["remove"]) : nil
      in_card = s["add"].present? ? find_card(s["add"]) : nil
      out_qty = out_card ? s["remove_quantity"].to_i : 0
      in_qty = in_card ? s["add_quantity"].to_i : 0

      problem =
        if s["remove"].present? && !out_card then "« #{s['remove']} » est inconnue"
        elsif s["add"].present? && !in_card then "« #{s['add']} » n'est pas dans ta collection"
        elsif out_card && in_deck[out_card.name].to_i < out_qty then "#{out_card.name} : seulement #{in_deck[out_card.name].to_i} dans le deck"
        elsif in_card && !in_card.is_basic && in_card.available < (in_deck[in_card.name].to_i + in_qty)
          "#{in_card.name} : pas assez d'exemplaires disponibles"
        elsif in_card && !in_card.is_basic && in_deck[in_card.name].to_i + in_qty > DeckAi::MAX_COPIES
          "#{in_card.name} : plus de #{DeckAi::MAX_COPIES} exemplaires"
        elsif out_qty.zero? && in_qty.zero? then "échange vide"
        end
      if problem
        warnings << "Échange ignoré (#{problem})."
        next
      end
      {
        remove: out_card&.name, remove_quantity: out_qty, remove_fr: out_card&.name_fr,
        add: in_card&.name, add_quantity: in_qty, add_fr: in_card&.name_fr, add_scryfall_id: in_card&.scryfall_id,
        reason: s["reason"]
      }
    end
    { swaps: swaps, warnings: warnings }
  end
end
