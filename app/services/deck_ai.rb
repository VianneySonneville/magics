# Fonctions communes au générateur et à l'optimiseur de deck (prompts envoyés à Claude).
# Les classes qui l'incluent doivent définir @index (CollectionIndex).
module DeckAi
  POOL_TEXT_LIMIT = 320
  DECK_SIZE = 60
  MAX_COPIES = 4

  # « Nom | coût | type | F/E | texte | dispo »
  def pool_line(e, avail)
    stats = e.power ? "#{e.power}/#{e.toughness}" : (e.loyalty ? "loyauté #{e.loyalty}" : "-")
    text = e.oracle_text.to_s.gsub(/\s+/, " ")
    text = "#{text[0, POOL_TEXT_LIMIT]}…" if text.size > POOL_TEXT_LIMIT
    dispo = e.is_basic ? "illimité" : avail
    "#{e.name} | #{e.mana_cost.presence || '-'} | #{e.type_line} | #{stats} | #{text} | #{dispo}"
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
end
