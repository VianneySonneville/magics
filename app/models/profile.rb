class Profile < ApplicationRecord
  has_many :collection_items, dependent: :delete_all
  has_many :decks, dependent: :destroy

  normalizes :name, with: ->(n) { n.to_s.strip }
  validates :name, presence: true, uniqueness: { case_sensitive: false }, length: { maximum: 30 }
end
