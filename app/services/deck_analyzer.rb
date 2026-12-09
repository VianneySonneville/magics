# Analyse détaillée d'un deck par Claude : plan de jeu, synergies, combos, forces/faiblesses, mulligan, pistes.
#
#   DeckAnalyzer.new(cards: [{ name: "Opt", quantity: 4 }, ...], format: "standard", archetype: "Tempo",
#                    diagnostics: ["⚠ Coût moyen 3,4"], profile: profil).call
#   # => { analysis: { score:, verdict:, ... }, warnings:, usage: }
class DeckAnalyzer
  include DeckAi
  Error = ClaudeRunner::Error

  STR = { type: "string" }.freeze
  STRS = { type: "array", items: STR }.freeze
  NAMED = ->(desc) {
    {
      type: "array",
      items: {
        type: "object", additionalProperties: false, required: %w[title cards explanation],
        properties: {
          title: { type: "string", description: "Titre court" },
          cards: { type: "array", items: STR, description: "Noms anglais exacts des cartes concernées (du deck)" },
          explanation: { type: "string", description: desc }
        }
      }
    }
  }

  OUTPUT_SCHEMA = {
    type: "object",
    additionalProperties: false,
    required: %w[score verdict archetype game_plan synergy_balance how_to_play synergies combos strengths weaknesses warnings
                 mulligan matchups improvements],
    properties: {
      score: { type: "integer", description: "Note de construction de 1 à 10" },
      verdict: { type: "string", description: "Avis global en 2-3 phrases" },
      archetype: { type: "string", description: "Archétype réel du deck (ex. « Aggro Boros tribal Humains »)" },
      game_plan: { type: "string", description: "Comment le deck gagne, en 3-5 phrases" },
      synergy_balance: {
        type: "object", additionalProperties: false, required: %w[engine enablers payoffs exploits comment],
        properties: {
          engine: { type: "string", description: "La synergie principale, en quelques mots" },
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
          enablers: { type: "integer", description: "Nombre de cartes (exemplaires) qui produisent l'effet" },
          payoffs: { type: "integer", description: "Nombre de cartes (exemplaires) qui exploitent l'effet" },
          comment: { type: "string", description: "Le ratio est-il bon ? Quels moments de la ressource ne sont pas exploités alors qu'ils pourraient l'être ? Plan B ?" }
        }
      },
      how_to_play: { type: "array", items: STR, description: "Déroulé type : début, milieu, fin de partie, pièges à éviter" },
      synergies: NAMED.("Comment ces cartes fonctionnent ensemble"),
      combos: NAMED.("Séquence précise à jouer et résultat obtenu"),
      strengths: STRS,
      weaknesses: STRS,
      warnings: { type: "array", items: STR, description: "Problèmes de construction concrets (mana, courbe, cartes hors-plan, anti-synergies)" },
      mulligan: { type: "string", description: "Quelles mains garder ou mulliganer" },
      matchups: { type: "string", description: "Contre quels types de decks il est bon ou fragile" },
      improvements: { type: "array", items: STR, description: "Pistes d'amélioration concrètes, de la plus importante à la moins importante" }
    }
  }.freeze

  SYSTEM_PROMPT = <<~PROMPT.freeze
    Tu es un joueur et coach expert de Magic: The Gathering Arena. On te donne un deck de 60 cartes (texte oracle
    complet) et un diagnostic chiffré automatique. Analyse-le avec honnêteté, comme pour un ami qui veut progresser :
    - identifie le plan de jeu réel et l'archétype, même s'il n'est pas explicite ;
    - repère les synergies et les vrais combos (cite les cartes par leur nom anglais exact tel que dans la liste),
      en expliquant la séquence de jeu ; n'invente pas d'interaction qui n'existe pas dans les textes ;
    - signale les cartes hors-plan, anti-synergies, problèmes de mana, de courbe, de retraits ou de pioche ;
    - donne des conseils de pilotage concrets (mulligan, ordre de jeu, cibles prioritaires) ;
    - compte les activateurs et les récompenses de la synergie principale : un deck plein d'activateurs avec 3
      récompenses ne fonctionne que si on les pioche ; dis-le clairement et chiffre-le ;
    - juge la variété des éphémères et rituels (retraits seulement, ou aussi pioche, protection, tempo…) ;
    - note la construction de 1 (injouable) à 10 (deck compétitif bien huilé).

    #{DeckAi::SYNERGY_PRINCIPLES.gsub(/^/, '    ').strip}

    Repères 60 cartes : aggro 20-22 terrains, midrange 23-25, contrôle 25-27 ; 13 sources pour une couleur
    principale jouée tôt, 21 pour un CC au tour 2.
    Rédige tout en français (garde les noms de cartes en anglais exact dans les champs « cards »).
    Dans tous les textes, cite les cartes par leur nom anglais exact (l'application affiche automatiquement le nom français).
  PROMPT

  def initialize(cards:, profile:, format: nil, archetype: nil, diagnostics: [], deck_id: nil)
    @cards = Array(cards).map { |c| { name: (c[:name] || c["name"]).to_s, quantity: (c[:quantity] || c["quantity"]).to_i } }
                         .select { |c| c[:name].present? && c[:quantity].positive? }
    @format = format.presence
    @archetype = archetype.presence
    @diagnostics = Array(diagnostics).map(&:to_s).reject(&:blank?)
    @index = CollectionIndex.new(profile: profile, exclude_deck_id: deck_id)
  end

  def call
    raise Error, "Le deck est vide." if @cards.empty?
    deck = @cards.filter_map { |c| (e = find_card(c[:name])) && [e, c[:quantity]] }
    data, usage = ClaudeRunner.new.call(system: SYSTEM_PROMPT, prompt: user_prompt(deck), schema: OUTPUT_SCHEMA)
    { analysis: clean(data), usage: usage, backend: usage[:backend] }
  end

  private

  def user_prompt(deck)
    total = deck.sum { |_, q| q }
    lines = deck.sort_by { |e, _| [e.primary_type == "Land" ? 1 : 0, e.cmc.to_f, e.name] }.map do |e, q|
      stats = e.power ? "#{e.power}/#{e.toughness}" : (e.loyalty ? "loyauté #{e.loyalty}" : "-")
      "#{q}x #{e.name} | #{e.mana_cost.presence || '-'} | #{e.type_line} | #{rarity_label(e)} | #{stats} | #{e.oracle_text.to_s.gsub(/\s+/, ' ')}"
    end
    <<~TXT
      #{"Format : #{Card::ARENA_FORMATS[@format] || @format}" if @format}
      #{"Archétype annoncé par le joueur : #{@archetype}" if @archetype}

      ## Deck (#{total} cartes)
      Quantité x Nom | coût | type | rareté | F/E | texte
      #{lines.join("\n")}

      ## Diagnostic automatique
      #{@diagnostics.any? ? @diagnostics.map { |d| "- #{d}" }.join("\n") : '(aucun)'}
    TXT
  end

  # Ajoute les noms français des cartes citées (pour l'affichage et les infobulles).
  def clean(data)
    data["score"] = data["score"].to_i.clamp(1, 10)
    %w[synergies combos].each do |k|
      data[k] = Array(data[k]).map do |s|
        s.merge("cards" => Array(s["cards"]).map do |n|
          e = find_card(n)
          e ? { "name" => e.name, "name_fr" => e.name_fr } : { "name" => n }
        end)
      end
    end
    data
  end
end
