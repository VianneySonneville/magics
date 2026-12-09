# Deck validé : ses cartes sont réservées (indisponibles pour les autres decks).
# Brouillon (par défaut, y compris pour les decks existants) : ses cartes restent disponibles ailleurs.
class AddValidatedToDecks < ActiveRecord::Migration[8.1]
  def change
    add_column :decks, :validated, :boolean, default: false, null: false
  end
end
