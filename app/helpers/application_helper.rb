module ApplicationHelper
  COLOR_NAMES = { "W" => "Blanc", "U" => "Bleu", "B" => "Noir", "R" => "Rouge", "G" => "Vert", "C" => "Incolore" }.freeze

  # "{2}{U}{U}" -> icônes de mana Scryfall
  def mana_symbols(cost)
    return "" if cost.blank?
    safe_join(cost.scan(/\{([^}]+)\}/).flatten.map { |s| mana_icon(s) })
  end

  def mana_icon(symbol)
    file = symbol.delete("/").upcase
    image_tag("https://svgs.scryfall.io/card-symbols/#{file}.svg", alt: "{#{symbol}}", class: "mana", loading: "lazy")
  end

  def color_pips(colors)
    colors = Array(colors)
    return mana_icon("C") if colors.empty?
    safe_join(colors.map { |c| mana_icon(c) })
  end

  def type_fr(type) = Card::TYPES[type] || "Autre"

  RARITY_FR = { "common" => "Commune", "uncommon" => "Peu commune", "rare" => "Rare", "mythic" => "Mythique",
                "special" => "Spéciale", "bonus" => "Bonus" }.freeze
  def rarity_fr(r) = RARITY_FR[r] || r.to_s.capitalize
end
