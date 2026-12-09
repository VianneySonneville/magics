class AddAnalysisToDecks < ActiveRecord::Migration[8.1]
  def change
    add_column :decks, :analysis, :json
    add_column :decks, :analyzed_at, :datetime
  end
end
