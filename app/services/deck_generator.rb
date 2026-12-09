# Génère (ou complète) un deck avec Claude à partir des cartes disponibles de la collection.
#
#   DeckGenerator.new(
#     colors: %w[U R], tribes: "Elfe", synergy: "regard / pioche", archetype: "tempo",
#     format: "standard", locked: [{ name: "Opt", quantity: 4 }], exclude_deck_id: 3
#   ).call
#
# `locked` : cartes déjà présentes dans le deck (mode « compléter ») ; Claude les garde et complète.
# Le résultat est vérifié côté Ruby (noms connus, 4 exemplaires max, disponibilité, 60 cartes).
class DeckGenerator
  include DeckAi
  DECK_SIZE = 60
  MAX_COPIES = 4

  Error = ClaudeRunner::Error

  OUTPUT_SCHEMA = {
    type: "object",
    additionalProperties: false,
    required: %w[deck_name strategy synergy cards notes],
    properties: {
      deck_name: { type: "string", description: "Nom court et évocateur du deck" },
      strategy: { type: "string", description: "Plan de jeu en 3 à 6 phrases, en français" },
      synergy: {
        type: "object", additionalProperties: false, required: %w[engine exploits backup_plan],
        properties: {
          engine: { type: "string", description: "La synergie : ce qui la produit, ce qui l'exploite, comment elle gagne" },
          exploits: {
            type: "array",
            description: "Moments de la vie de la ressource exploités par le deck (création, présence, coût, mort, retour…)",
            items: {
              type: "object", additionalProperties: false, required: %w[moment cards],
              properties: {
                moment: { type: "string", description: "Ex. « Quand un jeton meurt : drain de 1 »" },
                cards: { type: "array", items: { type: "string" }, description: "Noms anglais exacts des cartes du deck" }
              }
            }
          },
          backup_plan: { type: "string", description: "Comment le deck joue quand la synergie n'est pas en place" }
        }
      },
      cards: {
        type: "array",
        description: "Liste COMPLÈTE du deck (cartes imposées et terrains de base compris)",
        items: {
          type: "object",
          additionalProperties: false,
          required: %w[name quantity role category],
          properties: {
            name: { type: "string", description: "Nom anglais exact, tel qu'il apparaît dans la réserve" },
            quantity: { type: "integer" },
            role: { type: "string", description: "Rôle de la carte dans le deck, en quelques mots" },
            category: { type: "string", enum: DeckAi::CATEGORIES.keys,
                        description: "enabler = produit l'effet de la synergie ; payoff = l'exploite ; both = les deux" }
          }
        }
      },
      notes: { type: "string", description: "Conseils de mulligan / jeu, points faibles, cartes à acquérir" }
    }
  }.freeze

  SYSTEM_PROMPT = <<~PROMPT.freeze
    Tu es un excellent deckbuilder de Magic: The Gathering Arena. Tu construis des decks de 60 cartes
    cohérents et jouables UNIQUEMENT avec les cartes de la réserve fournie (la collection disponible du joueur).

    Règles impératives :
    - Exactement #{DECK_SIZE} cartes au total (cartes imposées et terrains de base compris).
    - Maximum #{MAX_COPIES} exemplaires d'une même carte, sauf les terrains de base (illimités).
    - Ne jamais dépasser la quantité « dispo » d'une carte, et n'utiliser que des noms présents dans la réserve,
      écrits exactement comme dans la réserve (nom anglais).
    - Les cartes imposées doivent toutes figurer dans la liste finale, au moins dans la quantité imposée.
    - Respecter les couleurs demandées.

    Principes de construction (60 cartes) :
    - Terrains selon l'archétype : aggro 20-22 (pic de courbe à 1-2), tempo 20-22 (pic à 2), midrange 23-25
      (pic à 2-3), contrôle 25-27, rampe 24-27 (accélérateurs de mana compris), combo 18-24.
      Repère : 24 terrains pour un coût moyen de 3, -1 par point de coût moyen en dessous, +1 au-dessus
      (entre 20 et 27). Une carte double face avec un terrain au verso compte pour ~0,5 terrain.
    - Répartition des cartes : aggro 22-28 créatures ; tempo 12-18 menaces ; midrange ~14-20 menaces et
      8-12 retraits/perturbations ; contrôle 4-8 conditions de victoire ; rampe ~8-12 accélérateurs et ~6-10 finisseurs.
    - Courbe : un aggro veut 8+ jeux à 1-2 manas ; la plupart des decks veulent jouer aux tours 2 et 3 ;
      éviter l'accumulation à 4+ sauf en rampe.
    - Sources de couleur (Karsten, 60 cartes, ~90 % de lancer à temps) : C au tour 1 → 14 sources ;
      1C → 13 ; 2C → 12 ; 3C → 10 ; CC au tour 2 → 21 ; 1CC → 18 ; 2CC → 16 ; CCC → 23.
      Un terrain bicolore compte comme source pour ses deux couleurs. Privilégier les terrains bicolores
      disponibles dans les couleurs du deck, puis répartir les terrains de base selon les symboles de mana.
    #{DeckAi::SYNERGY_PRINCIPLES.gsub(/^/, '    ').strip}

    - Nombre d'exemplaires : 4 pour le cœur du deck, 3 pour une carte forte mais lourde, 2 pour une carte
      situationnelle, 1 pour un plan B. La jouabilité passe avant le thème.
    - Vérifie le total (60) avant de répondre.
    - Rédige stratégie, rôles et notes en français.
    - Dans tous les textes, cite les cartes par leur nom anglais exact (l'application affiche automatiquement le nom français).
  PROMPT

  def initialize(colors: [], tribes: nil, synergy: nil, archetype: nil, format: nil, land_count: nil,
                 extra: nil, locked: [], exclude_deck_id: nil, profile:, inspiration: [])
    @colors = Array(colors).map(&:to_s).map(&:upcase) & %w[W U B R G]
    @tribes = tribes.to_s.strip
    @synergy = synergy.to_s.strip
    @archetype = archetype.to_s.strip
    @format = format.to_s.strip.presence
    @land_count = land_count.to_i if land_count.present?
    @extra = extra.to_s.strip
    @locked = Array(locked).map { |c| { name: c[:name] || c["name"], quantity: (c[:quantity] || c["quantity"]).to_i } }
                           .select { |c| c[:name].present? && c[:quantity].positive? }
    @inspiration = Array(inspiration).map { |c| { name: (c[:name] || c["name"]).to_s, quantity: (c[:quantity] || c["quantity"]).to_i } }
                                     .select { |c| c[:name].present? && c[:quantity].positive? }
    @index = CollectionIndex.new(profile: profile, exclude_deck_id: exclude_deck_id)
  end

  def call
    pool = build_pool
    raise Error, "Aucune carte disponible ne correspond à ces critères." if pool.empty?

    data, usage = ClaudeRunner.new.call(system: SYSTEM_PROMPT, prompt: user_prompt(pool), schema: OUTPUT_SCHEMA)
    repair(data).merge(usage: usage, backend: usage[:backend])
  end

  private

  # Cartes disponibles, légales dans le format, dans les couleurs demandées (+ celles des cartes imposées).
  def build_pool
    locked_qty = @locked.to_h { |c| [c[:name], c[:quantity]] }
    allowed = @colors.dup
    allowed |= colors_needed(@locked.filter_map { |c| @index.by_name[c[:name]] })

    @index.entries.select do |e|
      next false unless e.available.positive?
      next false if @format && !%w[legal restricted].include?(e.legalities.to_h[@format])
      next false unless fits_colors?(e, allowed)
      true
    end.map do |e|
      [e, e.available - locked_qty[e.name].to_i]
    end
  end

  def user_prompt(pool)
    criteria = []
    criteria << "Couleurs : #{@colors.join(', ')}" if @colors.any?
    criteria << "Format : #{Card::ARENA_FORMATS[@format] || @format}" if @format
    criteria << "Types de créatures / tribus à mettre en avant : #{@tribes}" if @tribes.present?
    criteria << "Synergie / mécanique centrale : #{@synergy}" if @synergy.present?
    criteria << "Archétype : #{@archetype}" if @archetype.present?
    criteria << "Nombre de terrains souhaité : #{@land_count}" if @land_count
    criteria << "Consignes supplémentaires : #{@extra}" if @extra.present?
    criteria << "Aucun critère particulier : propose le meilleur deck possible." if criteria.empty? && @inspiration.empty?

    locked_total = @locked.sum { |c| c[:quantity] }
    locked_block =
      if @locked.any?
        <<~TXT
          ## Cartes imposées (déjà dans le deck : #{locked_total} cartes, il en manque #{DECK_SIZE - locked_total})
          #{@locked.map { |c| "#{c[:quantity]}x #{c[:name]}" }.join("\n")}

          Complète ce deck jusqu'à #{DECK_SIZE} cartes en restant cohérent avec ces cartes.
        TXT
      elsif @inspiration.any?
        <<~TXT
          ## Deck d'inspiration (construit par le joueur)
          #{@inspiration.map { |c| "#{c[:quantity]}x #{c[:name]}" }.join("\n")}

          Construis TA PROPRE version de ce deck (#{DECK_SIZE} cartes) : mêmes couleurs, même plan de jeu et même
          synergie centrale, mais avec tes choix de deckbuilder. Garde les meilleures cartes du joueur, écarte celles
          qui sont hors-plan ou faibles, ajoute des cartes de la réserve qui servent mieux la synergie, et corrige la
          base de mana et la courbe. Dans les notes, explique les principales différences avec la version du joueur.
        TXT
      else
        "Construis un deck complet de #{DECK_SIZE} cartes."
      end

    <<~TXT
      ## Critères
      #{criteria.map { |c| "- #{c}" }.join("\n")}

      #{locked_block}

      ## Réserve disponible (#{pool.size} cartes)
      Format : Nom | coût | type | rareté | F/E | texte | dispo (exemplaires utilisables en plus des cartes imposées)
      #{pool.map { |e, avail| pool_line(e, avail) }.join("\n")}
    TXT
  end

  # Vérifie et corrige la réponse : noms, quantités, disponibilité, cartes imposées, total de 60.
  def repair(data)
    warnings = []
    deck = {} # name => { qty:, role:, locked: }
    lookup = build_lookup

    @locked.each do |c|
      e = lookup[c[:name].downcase]
      next warnings << "Carte imposée inconnue : #{c[:name]}" unless e
      deck[e.name] = { qty: c[:quantity], role: "Carte imposée", locked: true }
    end

    Array(data["cards"]).each do |c|
      e = lookup[c["name"].to_s.downcase]
      unless e
        warnings << "« #{c['name']} » n'est pas dans ta collection disponible : ignorée."
        next
      end
      slot = deck[e.name] ||= { qty: 0, role: c["role"], locked: false }
      slot[:category] = c["category"]
      slot[:role] = c["role"] if slot[:locked] && c["role"].present?
      wanted = [c["quantity"].to_i, slot[:qty]].max # la liste de Claude inclut les cartes imposées
      cap = e.is_basic ? Float::INFINITY : [MAX_COPIES, e.available].min
      if wanted > cap
        warnings << "#{e.name} : #{wanted} demandés, #{cap} possibles."
        wanted = cap
      end
      slot[:qty] = wanted
    end

    total = deck.values.sum { |s| s[:qty] }
    if total < DECK_SIZE
      added = fill_with_basics(deck, DECK_SIZE - total, lookup)
      warnings << "#{added} terrain(s) de base ajouté(s) pour atteindre #{DECK_SIZE} cartes." if added.positive?
    elsif total > DECK_SIZE
      trim(deck, total - DECK_SIZE, lookup)
      warnings << "#{total - DECK_SIZE} carte(s) retirée(s) pour revenir à #{DECK_SIZE} cartes."
    end

    {
      deck_name: data["deck_name"],
      strategy: data["strategy"],
      notes: data["notes"],
      warnings: warnings,
      cards: deck.filter_map do |name, s|
        next unless s[:qty].positive?
        e = lookup[name.downcase]
        { name: name, scryfall_id: e.scryfall_id, quantity: s[:qty].to_i, role: s[:role],
          category: s[:category] || (e.primary_type == "Land" ? "land" : nil) }
      end
    }.then { |r| add_synergy_check(r, data["synergy"], warnings) }
  end

  # Équilibre activateurs / récompenses calculé sur le deck final (et non sur la parole de Claude).
  def add_synergy_check(result, synergy, warnings)
    bal = synergy_balance(result[:cards])
    total = bal[:enablers] + bal[:payoffs]
    if total.positive? && bal[:payoffs].positive? && bal[:enablers] > total * 0.65
      warnings << "Paquet synergie déséquilibré : #{bal[:enablers]} activateurs pour #{bal[:payoffs]} récompenses " \
                  "(repère : 50/50 à 60/40)."
    end
    if bal[:enablers].positive? && bal[:payoffs] < 6
      warnings << "Seulement #{bal[:payoffs]} récompense(s) pour #{bal[:enablers]} activateur(s) : " \
                  "#{bal[:payoff_odds]} % de chances d'en avoir une au tour 4. La synergie sera souvent absente."
    end
    result.merge(synergy: (synergy || {}).merge(bal.transform_keys(&:to_s)))
  end

  BASIC_FOR = { "W" => "Plains", "U" => "Island", "B" => "Swamp", "R" => "Mountain", "G" => "Forest" }.freeze

  def fill_with_basics(deck, missing, lookup)
    pips = Hash.new(0)
    needed = colors_needed(deck.keys.map { |n| lookup[n.downcase] }) | @colors
    deck.each do |name, s|
      ManaColors.pips(lookup[name.downcase].mana_cost, needed).each { |c, n| pips[c] += n * s[:qty] }
    end
    @colors.each { |c| pips[c] += 1 } if pips.empty?
    return 0 if pips.empty?

    total_pips = pips.values.sum.to_f
    shares = pips.to_h { |c, n| [c, (missing * n / total_pips).floor] }
    shares[pips.max_by { |_, n| n }[0]] += missing - shares.values.sum
    added = 0
    shares.each do |c, n|
      e = lookup[BASIC_FOR[c].downcase]
      next unless e && n.positive?
      (deck[e.name] ||= { qty: 0, role: "Terrain de base", locked: false })[:qty] += n
      added += n
    end
    added
  end

  # Retire l'excédent : d'abord sur les cartes non imposées les plus chères, en gardant les terrains.
  def trim(deck, excess, lookup)
    candidates = deck.reject { |_, s| s[:locked] }
                     .sort_by { |name, _| e = lookup[name.downcase]; [e.primary_type == "Land" ? 1 : 0, -e.cmc.to_f] }
    candidates.each do |_, s|
      break if excess.zero?
      take = [s[:qty] - 1, excess].min
      take = [s[:qty], excess].min if take <= 0
      s[:qty] -= take
      excess -= take
    end
  end
end
