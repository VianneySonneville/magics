class DeckCard < ApplicationRecord
  belongs_to :deck
  belongs_to :card
  validates :quantity, numericality: { greater_than: 0 }
end
