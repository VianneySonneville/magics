class Deck < ApplicationRecord
  belongs_to :profile
  has_many :deck_cards, dependent: :delete_all
  has_many :cards, through: :deck_cards
  validates :name, presence: true

  def total_cards = deck_cards.sum(:quantity)

  # Couleurs nécessaires pour lancer les cartes du deck (voir ManaColors).
  def colors
    ManaColors.for_cards(deck_cards.map { |dc| [dc.card.mana_cost, dc.card.colors, dc.card.primary_type == "Land"] })
  end

  # Remplace le contenu du deck. entries: [{ scryfall_id:, quantity: }]
  def replace_cards!(entries)
    transaction do
      deck_cards.delete_all
      ids = entries.map { |e| e[:scryfall_id] || e["scryfall_id"] }
      by_sid = Card.where(scryfall_id: ids).index_by(&:scryfall_id)
      entries.each do |e|
        card = by_sid[e[:scryfall_id] || e["scryfall_id"]]
        qty = (e[:quantity] || e["quantity"]).to_i
        next unless card && qty.positive?
        dc = deck_cards.find_or_initialize_by(card: card)
        dc.quantity = (dc.quantity.to_i if dc.persisted?).to_i + qty
        dc.save!
      end
    end
  end

  # Cartes dont le deck demande plus d'exemplaires que disponibles hors de lui (possédés − decks validés).
  def availability_conflicts
    index = CollectionIndex.new(profile: profile, exclude_deck_id: id)
    deck_cards.includes(:card).filter_map do |dc|
      e = index.by_name[dc.card.name]
      next if e&.is_basic
      avail = e&.available.to_i
      "#{dc.card.display_name} (#{dc.quantity} demandés, #{avail} libres)" if dc.quantity > avail
    end
  end

  def as_builder_json
    {
      id: id, name: name, description: description, format: format, strategy: strategy, validated: validated,
      analysis: analysis, analyzed_at: analyzed_at,
      cards: deck_cards.includes(:card).map do |dc|
        c = dc.card
        { name: c.name, scryfall_id: c.scryfall_id, quantity: dc.quantity,
          card: c.slice(:name, :printed_name, :scryfall_id, :mana_cost, :cmc, :type_line, :primary_type, :subtypes,
                        :oracle_text, :colors, :color_identity, :rarity, :image_small, :image_normal, :is_basic,
                        :power, :toughness, :name_fr, :type_line_fr, :oracle_text_fr,
                        :image_fr_normal, :image_fr_back) }
      end
    }
  end
end
