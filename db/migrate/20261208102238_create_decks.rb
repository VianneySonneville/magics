class CreateDecks < ActiveRecord::Migration[8.1]
  def change
    create_table :decks do |t|
      t.string :name
      t.text :description
      t.string :format, default: "standard"
      t.text :strategy

      t.timestamps
    end
  end
end
