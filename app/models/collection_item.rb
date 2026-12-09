class CollectionItem < ApplicationRecord
  belongs_to :profile
  belongs_to :card, primary_key: :scryfall_id, foreign_key: :scryfall_id, optional: true
end
