# Fonctions communes au générateur et à l'optimiseur de deck (prompts envoyés à Claude).
# Les classes qui l'incluent doivent définir @index (CollectionIndex).
module DeckAi
  POOL_TEXT_LIMIT = 320
  DECK_SIZE = 60
  MAX_COPIES = 4

  # Catégorie de chaque carte dans le deck (demandée à Claude, utilisée pour vérifier l'équilibre de la synergie).
  CATEGORIES = {
    "enabler" => "Activateur", "payoff" => "Récompense", "both" => "Activateur + récompense",
    "threat" => "Menace", "removal" => "Retrait", "interaction" => "Interaction", "card_advantage" => "Pioche / sélection",
    "protection" => "Protection", "ramp" => "Accélération", "land" => "Terrain", "other" => "Autre"
  }.freeze

  # Principes partagés par le générateur, l'optimiseur et l'analyse.
  SYNERGY_PRINCIPLES = <<~TXT.freeze
    Synergies : activateurs ET récompenses
    - Une synergie a deux types de cartes. Les ACTIVATEURS produisent l'effet : cartes qui font regarder (scry),
      sacrifier, gagner de la vie, piocher une 2e carte… Les RÉCOMPENSES exploitent l'effet : « chaque fois que vous
      regardez… », « quand une créature meurt… ». Sans récompense en jeu, les activateurs ne font presque rien.
    - Une partie ne voit qu'environ 10 cartes au tour 4. Chances d'avoir au moins une récompense selon leur nombre
      dans le deck : 3 → 43 % ; 6 → 68 % ; 8 → 79 % ; 10 → 86 % ; 12 → 91 %.
      Vise au moins 8 récompenses, en 3-4 exemplaires des meilleures. Si la réserve en contient moins de 6, la synergie
      reste un BONUS et pas le plan principal.
    - Pas plus d'activateurs que nécessaire : environ 1 à 2 activateurs par récompense, jamais 10 pour 1.
      Un activateur doit être une bonne carte par lui-même (une créature efficace qui fait aussi regarder).
      Les cartes à la fois activateur et récompense sont les plus précieuses.
    - Le deck doit avoir un plan B quand la synergie n'est pas en place : menaces efficaces, retraits, avantage de cartes.
    - Protège et trouve les récompenses : pioche, sélection, recherche, contresorts ou protection selon les couleurs.

    Puissance des cartes et rareté
    - À rôle égal, préfère les cartes de rareté plus élevée (mythique > rare > peu commune > commune) : elles sont
      en général plus puissantes, surtout les menaces, les finisseurs et les retraits.
    - Ce n'est pas absolu : une commune ou une peu commune qui sert mieux le plan (activateur bon marché,
      récompense de la synergie, sort efficace à bas coût) garde sa place. Juge d'abord sur le texte, puis la rareté
      départage.

    Éphémères et rituels : varier les rôles
    - Ne te limite pas aux retraits de créature. Les sorts non-créature peuvent piocher ou filtrer (trouver les
      récompenses), contrer, protéger (indestructible, hexproof, renvoi en main), faire un tour de combat, renvoyer en
      main pour gagner du tempo, infliger des dégâts directs pour finir, créer des jetons, récupérer depuis le
      cimetière, accélérer le mana, gérer artefacts et enchantements.
    - Choisis-les pour ce qu'ils apportent AU PLAN : un deck regard veut des sorts qui font regarder ET piocher ;
      un aggro veut des tours de combat et des dégâts directs ; un contrôle veut des contres et de la pioche.
    - Repère pour un midrange : 6-9 retraits, 3-5 cartes d'avantage, 2-4 protections ou contres selon les couleurs.
  TXT

  # Équilibre de la synergie d'après les catégories : { enablers:, payoffs:, payoff_odds: }
  def synergy_balance(cards)
    count = ->(cats) { cards.sum { |c| cats.include?(c[:category].to_s) ? c[:quantity].to_i : 0 } }
    enablers = count.(%w[enabler both])
    payoffs = count.(%w[payoff both])
    { enablers: enablers, payoffs: payoffs, payoff_odds: at_least_one(payoffs) }
  end

  # Chance (%) d'avoir vu au moins une de ces cartes après 10 cartes (tour 4 environ) dans 60.
  def at_least_one(n, deck: DECK_SIZE, seen: 10)
    return 0 if n <= 0
    miss = (0...seen).reduce(1.0) { |p, i| p * (deck - n - i).clamp(0, deck) / (deck - i) }
    ((1 - miss) * 100).round
  end

  RARITY = { "common" => "commune", "uncommon" => "peu commune", "rare" => "rare", "mythic" => "mythique" }.freeze

  def rarity_label(e) = e.is_basic ? "base" : RARITY[e.rarity] || e.rarity.to_s

  # « Nom | coût | type | rareté | F/E | texte | dispo »
  def pool_line(e, avail)
    stats = e.power ? "#{e.power}/#{e.toughness}" : (e.loyalty ? "loyauté #{e.loyalty}" : "-")
    text = e.oracle_text.to_s.gsub(/\s+/, " ")
    text = "#{text[0, POOL_TEXT_LIMIT]}…" if text.size > POOL_TEXT_LIMIT
    dispo = e.is_basic ? "illimité" : avail
    "#{e.name} | #{e.mana_cost.presence || '-'} | #{e.type_line} | #{rarity_label(e)} | #{stats} | #{text} | #{dispo}"
  end

  # Nom (anglais, français ou face avant d'une carte double) -> entrée de la collection
  def build_lookup
    @lookup ||= begin
      h = {}
      @index.entries.each do |e|
        h[e.name_fr.downcase] ||= e if e.name_fr.present?
        h[e.printed_name.downcase] ||= e if e.printed_name.present?
        h[e.name.split(" // ").first.downcase] ||= e
      end
      @index.entries.each { |e| h[e.name.downcase] = e }
      h
    end
  end

  def find_card(name) = build_lookup[name.to_s.strip.downcase]

  # Couleurs nécessaires pour lancer ces cartes (les hybrides et les versos n'ajoutent pas de couleur inutile).
  def colors_needed(entries)
    ManaColors.for_cards(entries.map { |e| [e.mana_cost, e.colors, e.primary_type == "Land"] })
  end

  # La carte a-t-elle sa place dans un deck de ces couleurs ? Terrains : selon les couleurs qu'ils produisent.
  def fits_colors?(e, colors)
    return true if colors.empty?
    return (Array(e.color_identity) - colors).empty? if e.primary_type == "Land"
    ManaColors.castable_with?(e.mana_cost, e.colors, colors)
  end
end
