class Card < ApplicationRecord
  BASIC_LANDS = %w[Plains Island Swamp Mountain Forest Wastes].freeze

  # Ordre de priorité pour classer une carte dans une seule catégorie.
  TYPES = {
    "Land" => "Terrain", "Creature" => "Créature", "Planeswalker" => "Planeswalker",
    "Battle" => "Bataille", "Instant" => "Éphémère", "Sorcery" => "Rituel",
    "Artifact" => "Artefact", "Enchantment" => "Enchantement"
  }.freeze

  # Formats jouables sur Arena (clés de `legalities` chez Scryfall).
  ARENA_FORMATS = {
    "standard" => "Standard", "alchemy" => "Alchemy", "explorer" => "Explorer",
    "historic" => "Historic", "timeless" => "Timeless", "brawl" => "Brawl"
  }.freeze

  has_many :collection_items, primary_key: :scryfall_id, foreign_key: :scryfall_id
  has_many :deck_cards, dependent: :restrict_with_error

  scope :basics, -> { where(is_basic: true) }

  def display_name = name_fr.presence || printed_name.presence || name

  # Construit les attributs à partir d'un objet carte Scryfall.
  def self.attributes_from_scryfall(c)
    faces = c["card_faces"] || []
    front = faces.first || c
    front_type = front["type_line"] || c["type_line"].to_s
    subtypes = front_type.split("—")[1].to_s.split
    img = c["image_uris"] || front["image_uris"] || {}
    oracle = c["oracle_text"] || faces.map { |f| "#{f['name']}: #{f['oracle_text']}" }.join("\n//\n")
    {
      scryfall_id: c["id"],
      oracle_id: c["oracle_id"] || front["oracle_id"],
      name: c["name"],
      printed_name: c["printed_name"] || front["printed_name"],
      lang: c["lang"],
      mana_cost: c["mana_cost"] || front["mana_cost"].to_s,
      cmc: c["cmc"] || 0,
      type_line: c["type_line"] || front_type,
      primary_type: TYPES.keys.find { |t| front_type.include?(t) } || "Other",
      subtypes: subtypes,
      oracle_text: oracle,
      colors: c["colors"] || front["colors"] || [],
      color_identity: c["color_identity"] || [],
      keywords: c["keywords"] || [],
      power: c["power"] || front["power"],
      toughness: c["toughness"] || front["toughness"],
      loyalty: c["loyalty"] || front["loyalty"],
      rarity: c["rarity"],
      set_code: c["set"],
      set_name: c["set_name"],
      collector_number: c["collector_number"],
      layout: c["layout"],
      is_basic: c["type_line"].to_s.include?("Basic") && BASIC_LANDS.include?(c["name"]),
      image_small: img["small"],
      image_normal: img["normal"],
      image_large: img["large"],
      image_art_crop: img["art_crop"],
      image_back: faces[1]&.dig("image_uris", "normal"),
      legalities: c["legalities"] || {},
      card_faces: faces,
      arena_id: c["arena_id"],
      scryfall_uri: c["scryfall_uri"],
      raw: c,
      fetched_at: Time.current
    }
  end

  def self.upsert_from_scryfall!(json)
    card = find_or_initialize_by(scryfall_id: json["id"])
    card.update!(attributes_from_scryfall(json))
    card
  end
end
