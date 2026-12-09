class HomeController < ApplicationController
  def index
    items = current_profile.collection_items
    @unique = items.count
    @copies = items.sum(:quantity)
    @missing = items.where.not(scryfall_id: Card.select(:scryfall_id)).count
    @deck_count = current_profile.decks.count
    @decks = current_profile.decks.order(updated_at: :desc).limit(8).includes(deck_cards: :card)
    @sync = ScryfallSync.status
    owned = Card.joins(:collection_items).where(collection_items: { profile_id: current_profile.id })
    @by_type = owned.group(:primary_type).sum("collection_items.quantity")
    @by_rarity = owned.group(:rarity).sum("collection_items.quantity")
  end
end
