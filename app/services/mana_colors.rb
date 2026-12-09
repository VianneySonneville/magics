# Couleurs réellement nécessaires pour lancer des cartes, d'après leur coût de mana.
#
# L'« identité couleur » de Scryfall compte toutes les couleurs présentes sur la carte : un coût hybride {W/B}
# ou le verso {G/W} d'une carte rendraient un deck blanc-bleu « blanc-bleu-noir-vert ». Ici :
# - {W} : blanc obligatoire ;
# - {W/B} : blanc OU noir (réglé selon les autres couleurs du deck) ;
# - {W/P} (phyrexian) et {2/W} : payables sans la couleur, ignorés.
module ManaColors
  WUBRG = %w[W U B R G].freeze

  module_function

  def order(colors) = colors.uniq.sort_by { |c| WUBRG.index(c) || 9 }

  # [couleurs obligatoires, [options de chaque symbole hybride]]
  def parse(cost)
    strict = []
    hybrids = []
    cost.to_s.scan(/\{([^}]+)\}/).flatten.each do |sym|
      parts = sym.split("/")
      colors = parts & WUBRG
      next if colors.empty?
      next if parts.include?("P") || parts.any? { |p| p.match?(/\A\d+\z/) }
      parts.size == 1 ? strict << colors.first : hybrids << colors
    end
    [strict.uniq, hybrids]
  end

  # Couleurs nécessaires pour un ensemble de cartes : entries = [[mana_cost, colors, land?], ...]
  def for_cards(entries)
    strict = []
    hybrids = []
    entries.each do |cost, colors, land|
      next if land
      s, h = parse(cost)
      s = Array(colors) & WUBRG if s.empty? && h.empty? # carte colorée sans coût de mana coloré (suspension…)
      strict |= s
      hybrids.concat(h)
    end
    resolve(strict, hybrids)
  end

  # Ajoute le moins de couleurs possible pour payer les symboles hybrides restants.
  def resolve(strict, hybrids)
    need = strict.dup
    loop do
      open = hybrids.reject { |opts| (opts & need).any? }
      break if open.empty?
      need << open.flatten.tally.max_by { |_, n| n }.first
    end
    order(need)
  end

  # La carte se lance-t-elle avec ces couleurs ?
  def castable_with?(cost, colors, allowed)
    s, h = parse(cost)
    s = Array(colors) & WUBRG if s.empty? && h.empty?
    (s - allowed).empty? && h.all? { |opts| (opts & allowed).any? }
  end

  # Couleurs à payer pour une carte dans un deck de couleurs `deck_colors` (hybride → couleur du deck si possible).
  def pips(cost, deck_colors)
    out = Hash.new(0)
    cost.to_s.scan(/\{([^}]+)\}/).flatten.each do |sym|
      parts = sym.split("/")
      colors = parts & WUBRG
      next if colors.empty? || parts.include?("P") || parts.any? { |p| p.match?(/\A\d+\z/) }
      out[(colors & deck_colors).first || colors.first] += 1
    end
    out
  end
end
