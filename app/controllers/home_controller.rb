class HomeController < ApplicationController
  def index
    @unique = CollectionItem.count
    @copies = CollectionItem.sum(:quantity)
    @missing = CollectionItem.where.not(scryfall_id: Card.select(:scryfall_id)).count
    @decks = Deck.order(updated_at: :desc).limit(8).includes(deck_cards: :card)
    @sync = ScryfallSync.status
    @by_type = Card.joins(:collection_item).group(:primary_type).sum("collection_items.quantity")
    @by_rarity = Card.joins(:collection_item).group(:rarity).sum("collection_items.quantity")
  end
end
