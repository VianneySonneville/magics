# Génère (ou complète) un deck avec Claude à partir des cartes disponibles de la collection.
#
#   DeckGenerator.new(
#     colors: %w[U R], tribes: "Elfe", synergy: "regard / pioche", archetype: "tempo",
#     format: "standard", locked: [{ name: "Opt", quantity: 4 }], exclude_deck_id: 3
#   ).call
#
# `locked` : cartes déjà présentes dans le deck (mode « compléter ») ; Claude les garde et complète.
# Le résultat est vérifié côté Ruby (noms connus, 4 exemplaires max, disponibilité, 60 cartes).
require "open3"
require "tmpdir"

class DeckGenerator
  MODEL = "claude-opus-5-5".freeze
  DECK_SIZE = 60
  MAX_COPIES = 4
  POOL_TEXT_LIMIT = 320

  class Error < StandardError; end

  OUTPUT_SCHEMA = {
    type: "object",
    additionalProperties: false,
    required: %w[deck_name strategy cards notes],
    properties: {
      deck_name: { type: "string", description: "Nom court et évocateur du deck" },
      strategy: { type: "string", description: "Plan de jeu en 3 à 6 phrases, en français" },
      cards: {
        type: "array",
        description: "Liste COMPLÈTE du deck (cartes imposées et terrains de base compris)",
        items: {
          type: "object",
          additionalProperties: false,
          required: %w[name quantity role],
          properties: {
            name: { type: "string", description: "Nom anglais exact, tel qu'il apparaît dans la réserve" },
            quantity: { type: "integer" },
            role: { type: "string", description: "Rôle de la carte dans le deck, en quelques mots" }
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
    - Nombre d'exemplaires : 4 pour le cœur du deck, 3 pour une carte forte mais lourde, 2 pour une carte
      situationnelle, 1 pour un plan B. La jouabilité passe avant le thème.
    - Vérifie le total (60) avant de répondre.
    - Rédige stratégie, rôles et notes en français.
  PROMPT

  def initialize(colors: [], tribes: nil, synergy: nil, archetype: nil, format: nil, land_count: nil,
                 extra: nil, locked: [], exclude_deck_id: nil)
    @colors = Array(colors).map(&:to_s).map(&:upcase) & %w[W U B R G]
    @tribes = tribes.to_s.strip
    @synergy = synergy.to_s.strip
    @archetype = archetype.to_s.strip
    @format = format.to_s.strip.presence
    @land_count = land_count.to_i if land_count.present?
    @extra = extra.to_s.strip
    @locked = Array(locked).map { |c| { name: c[:name] || c["name"], quantity: (c[:quantity] || c["quantity"]).to_i } }
                           .select { |c| c[:name].present? && c[:quantity].positive? }
    @index = CollectionIndex.new(exclude_deck_id: exclude_deck_id)
  end

  # Moteur utilisé : l'API Anthropic si une clé est configurée, sinon Claude Code en local
  # (`claude -p`, avec le compte claude.ai de l'utilisateur). Forçable avec DECK_GENERATOR_BACKEND=api|claude_code.
  def self.backend
    forced = ENV["DECK_GENERATOR_BACKEND"].to_s
    return forced.to_sym if %w[api claude_code].include?(forced)
    ENV["ANTHROPIC_API_KEY"].present? ? :api : :claude_code
  end

  def call
    pool = build_pool
    raise Error, "Aucune carte disponible ne correspond à ces critères." if pool.empty?

    data, usage = self.class.backend == :api ? via_api(pool) : via_claude_code(pool)
    repair(data).merge(usage: usage, backend: self.class.backend)
  end

  private

  # ---- Moteur 1 : API Anthropic (clé dans .env) ----

  def via_api(pool)
    message = request_claude(pool)
    raise Error, "Claude a refusé la demande (#{message.stop_details&.category})." if message.stop_reason == :refusal
    raise Error, "Réponse tronquée (max_tokens atteint)." if message.stop_reason == :max_tokens

    text = message.content.select { |b| b.type == :text }.map(&:text).join
    [JSON.parse(text), { input_tokens: message.usage.input_tokens, output_tokens: message.usage.output_tokens }]
  rescue JSON::ParserError
    raise Error, "Réponse de Claude illisible."
  rescue Anthropic::Errors::AuthenticationError, Anthropic::Errors::PermissionDeniedError
    raise Error, "Clé API Anthropic invalide : vérifie ANTHROPIC_API_KEY dans le fichier .env."
  rescue Anthropic::Errors::RateLimitError
    raise Error, "Limite de requêtes Anthropic atteinte, réessaie dans un moment."
  rescue Anthropic::Errors::APIConnectionError
    raise Error, "Impossible de joindre l'API Anthropic (connexion)."
  rescue Anthropic::Errors::APIStatusError => e
    raise Error, "Erreur API Anthropic (#{e.status}) : #{e.message}"
  end

  # ---- Moteur 2 : Claude Code en mode non interactif ----

  CLAUDE_CODE_TIMEOUT = 600 # secondes

  def via_claude_code(pool)
    bin = claude_code_bin or
      raise Error, "Ni clé API (ANTHROPIC_API_KEY) ni Claude Code (commande `claude`) trouvés."
    cmd = [
      "timeout", CLAUDE_CODE_TIMEOUT.to_s, bin, "-p",
      "--output-format", "json",
      "--json-schema", OUTPUT_SCHEMA.to_json,
      "--model", ENV.fetch("CLAUDE_CODE_MODEL", "opus"),
      "--effort", "high",
      "--tools", "",                 # aucun outil : Claude ne fait que raisonner sur la liste fournie
      "--strict-mcp-config",         # pas de serveurs MCP
      "--no-session-persistence",
      "--system-prompt", SYSTEM_PROMPT
    ]
    env = { "ANTHROPIC_API_KEY" => nil } # utilise la connexion claude.ai de Claude Code
    out, err, status = Dir.mktmpdir("magics-claude") do |dir|
      # dossier vide : aucun CLAUDE.md ni réglage de projet n'est chargé
      Open3.capture3(env, *cmd, stdin_data: user_prompt(pool), chdir: dir)
    end
    raise Error, "Claude Code n'a pas répondu en #{CLAUDE_CODE_TIMEOUT / 60} minutes." if status.exitstatus == 124

    result = JSON.parse(out) rescue nil
    unless status.success? && result && !result["is_error"] && result["structured_output"].is_a?(Hash)
      detail = result&.dig("result").presence || err.presence || out
      raise Error, "Claude Code a échoué : #{detail.to_s.strip[0, 400]}"
    end
    usage = result["usage"] || {}
    [result["structured_output"],
     { input_tokens: usage["input_tokens"].to_i + usage["cache_read_input_tokens"].to_i + usage["cache_creation_input_tokens"].to_i,
       output_tokens: usage["output_tokens"].to_i, duration_s: (result["duration_ms"].to_i / 1000.0).round }]
  end

  def claude_code_bin
    [ENV["CLAUDE_CODE_BIN"], File.expand_path("~/.local/bin/claude")].compact.find { |p| File.executable?(p) } ||
      ENV["PATH"].to_s.split(":").map { |d| File.join(d, "claude") }.find { |p| File.executable?(p) }
  end


  # Cartes disponibles, légales dans le format, dans les couleurs demandées (+ celles des cartes imposées).
  def build_pool
    locked_qty = @locked.to_h { |c| [c[:name], c[:quantity]] }
    allowed = @colors.dup
    @locked.each { |c| allowed |= Array(@index.by_name[c[:name]]&.color_identity) }

    @index.entries.select do |e|
      next false unless e.available.positive?
      next false if @format && !%w[legal restricted].include?(e.legalities.to_h[@format])
      next false if allowed.any? && !(Array(e.color_identity) - allowed).empty?
      true
    end.map do |e|
      [e, e.available - locked_qty[e.name].to_i]
    end
  end

  def request_claude(pool)
    client = Anthropic::Client.new
    stream = client.beta.messages.stream(
      model: MODEL,
      max_tokens: 32_000,
      betas: ["server-side-fallback-2026-07-01"],
      fallbacks: :default, # si le modèle refuse, l'API relance la requête sur un modèle de secours
      thinking: { type: "adaptive" },
      output_config: { effort: "high", format: { type: "json_schema", schema: OUTPUT_SCHEMA } },
      system_: SYSTEM_PROMPT,
      messages: [{ role: "user", content: user_prompt(pool) }]
    )
    stream.accumulated_message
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
    criteria << "Aucun critère particulier : propose le meilleur deck possible." if criteria.empty?

    locked_total = @locked.sum { |c| c[:quantity] }
    locked_block =
      if @locked.any?
        <<~TXT
          ## Cartes imposées (déjà dans le deck : #{locked_total} cartes, il en manque #{DECK_SIZE - locked_total})
          #{@locked.map { |c| "#{c[:quantity]}x #{c[:name]}" }.join("\n")}

          Complète ce deck jusqu'à #{DECK_SIZE} cartes en restant cohérent avec ces cartes.
        TXT
      else
        "Construis un deck complet de #{DECK_SIZE} cartes."
      end

    <<~TXT
      ## Critères
      #{criteria.map { |c| "- #{c}" }.join("\n")}

      #{locked_block}

      ## Réserve disponible (#{pool.size} cartes)
      Format : Nom | coût | type | F/E | texte | dispo (exemplaires utilisables en plus des cartes imposées)
      #{pool.map { |e, avail| pool_line(e, avail) }.join("\n")}
    TXT
  end

  def pool_line(e, avail)
    stats = e.power ? "#{e.power}/#{e.toughness}" : (e.loyalty ? "loyauté #{e.loyalty}" : "-")
    text = e.oracle_text.to_s.gsub(/\s+/, " ")
    text = "#{text[0, POOL_TEXT_LIMIT]}…" if text.size > POOL_TEXT_LIMIT
    dispo = e.is_basic ? "illimité" : avail
    "#{e.name} | #{e.mana_cost.presence || '-'} | #{e.type_line} | #{stats} | #{text} | #{dispo}"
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
        { name: name, scryfall_id: e.scryfall_id, quantity: s[:qty].to_i, role: s[:role] }
      end
    }
  end

  def build_lookup
    h = {}
    @index.entries.each do |e|
      h[e.printed_name.downcase] ||= e if e.printed_name.present?
      # cartes double face : « Front // Back » accessible aussi par le nom de face avant
      h[e.name.split(" // ").first.downcase] ||= e
    end
    @index.entries.each { |e| h[e.name.downcase] = e }
    h
  end

  BASIC_FOR = { "W" => "Plains", "U" => "Island", "B" => "Swamp", "R" => "Mountain", "G" => "Forest" }.freeze

  def fill_with_basics(deck, missing, lookup)
    pips = Hash.new(0)
    deck.each do |name, s|
      lookup[name.downcase].mana_cost.to_s.scan(/\{([^}]+)\}/).flatten.each do |sym|
        sym.split("/").each { |c| pips[c] += s[:qty] if BASIC_FOR.key?(c) }
      end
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
