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
    Synergies : la synergie est une RESSOURCE à exploiter, pas un thème à empiler
    - Une synergie a deux types de cartes. Les ACTIVATEURS produisent l'action (regarder, meuler, gagner des points
      de vie, sacrifier, créer des jetons…). Les RÉCOMPENSES transforment chaque action en avantage concret :
      marqueurs +1/+1, pioche, jetons, dégâts ou drain, retour depuis le cimetière, réduction de coût.
      Sans récompense en jeu, les activateurs ne font presque rien : 20 créatures qui font regarder et 3 cartes qui
      en profitent, c'est un deck qui ne marche que si on pioche ces 3 cartes.
    - Ratio dans le paquet synergie : entre 50/50 et 60/40 (activateurs / récompenses). Le paquet compte environ
      16 à 24 cartes sur les ~36 sorts, dont au moins 8 récompenses (en 3-4 exemplaires pour les meilleures).
      Le reste du deck : retraits, interaction et menaces du plan B.
    - Chances d'avoir au moins une récompense au tour 4 (~10 cartes vues) selon leur nombre : 3 → 43 % ;
      6 → 68 % ; 8 → 79 % ; 10 → 86 % ; 12 → 91 %. Si la réserve contient moins de 6 récompenses, la synergie reste
      un bonus et pas le plan principal.
    - Les meilleures cartes sont à la fois activateur ET récompense, ou servent deux axes (« cartes pont ») :
      garde-les en priorité. Chaque carte doit activer, récompenser, protéger, trouver la synergie ou finir la partie.
    - Exploite les sous-produits : la synergie doit alimenter un second axe. Exemple : surveiller remplit le cimetière,
      donc ajoute des cartes qui rejouent depuis le cimetière ; gagner des points de vie déclenche des cartes qui
      piochent ou posent des marqueurs ; sacrifier des jetons déclenche du drain.
    - Plan B obligatoire : le deck doit encore jouer correctement sans la synergie (menaces efficaces, retraits,
      pioche). Signale les cartes inutiles hors synergie : ce sont des risques.

    Méthode à appliquer à TOUTE synergie, y compris celles absentes des exemples ci-dessous :
    1. Nomme la RESSOURCE que la synergie produit : jetons, cartes au cimetière, points de vie gagnés, cartes
       regardées, marqueurs, sorts lancés, terrains joués, créatures d'une tribu, indices, énergie…
    2. Passe en revue chaque MOMENT de la vie de cette ressource et cherche dans la réserve les cartes qui le
       récompensent :
       a. quand elle est créée ou arrive (« chaque fois qu'une créature / un jeton arrive sous votre contrôle ») ;
       b. tant qu'elle est là (« pour chaque… », bonus d'équipe, seuils « si vous en avez X ou plus ») ;
       c. quand on la dépense comme coût (sacrifier, engager, convocation, exiler du cimetière, payer des points de vie) ;
       d. quand elle part ou meurt (« quand une créature meurt », « quand une carte quitte votre cimetière ») ;
       e. quand elle revient (retour depuis le cimetière, recréation, clignotement).
    3. Couvre au moins 2 ou 3 moments différents : la même ressource doit rapporter plusieurs fois
       (un jeton qui draine en arrivant, qui grossit l'équipe, puis qui pioche une carte en étant sacrifié).
    4. Trouve le second axe que ces moments alimentent (les morts remplissent le cimetière → récupération, etc.).
    Exemple complet avec les jetons : générateurs de jetons (activateurs) ; arrivée → drain ou marqueurs ;
    présence → bonus d'équipe, « +1/+1 pour chaque créature », convocation ; coût → autel de sacrifice qui pioche ou
    inflige des dégâts ; mort → « quand une créature que vous contrôlez meurt » : drain, pioche, marqueurs ;
    second axe : les créatures mortes nourrissent la récupération depuis le cimetière.

    Exemples d'activateurs → récompenses (même logique pour toute autre synergie) :
    - Regard / surveillance : sorts et créatures qui font regarder ou surveiller → « chaque fois que vous regardez /
      surveillez » : marqueurs, pioche, jetons, dégâts ; et cartes qui exploitent le cimetière rempli par la surveillance.
    - Meule / cimetière : meule, défausse, surveillance, sacrifice → retour depuis le cimetière (réanimation, flashback,
      évasion), créatures qui grandissent selon le cimetière (délire, seuil, descente), « quand une carte quitte votre
      cimetière ».
    - Gain de vie : lien de vie, gains ponctuels → « chaque fois que vous gagnez des points de vie » : marqueurs,
      pioche, drain, jetons, surveillance ; seuils de points de vie.
    - Sacrifice / aristocrates : fourrage (jetons, créatures qui reviennent) + autels de sacrifice → « quand une
      créature meurt » : drain, pioche, marqueurs.
    - Jetons : générateurs de jetons → bonus d'équipe, « chaque fois qu'une créature arrive », sacrifice.
    - Marqueurs +1/+1 : cartes qui posent des marqueurs → proliférer, bonus aux créatures avec marqueurs.
    - Sorts : éphémères et rituels bon marché → prouesse, « chaque fois que vous lancez un éphémère ou un rituel »,
      copies, récupération de sorts.
    - Artefacts / enchantements : beaucoup de permanents du type → constellation, affinité, « chaque fois qu'un
      artefact arrive ».
    - Terrains (atterrissage) : recherche et récupération de terrains → atterrissage.
    - Tribu : créatures du type → seigneurs, « chaque fois qu'un X arrive », réductions de coût.
    - Arrivée / clignotement : créatures avec un effet d'arrivée → cartes qui les font clignoter ou les rejouent.
    - Deuxième carte piochée, indices, énergie, équipements… : même raisonnement.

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
