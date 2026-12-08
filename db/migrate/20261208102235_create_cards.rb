class CreateCards < ActiveRecord::Migration[8.1]
  def change
    create_table :cards do |t|
      t.string :scryfall_id
      t.string :oracle_id
      t.string :name
      t.string :printed_name
      t.string :lang
      t.string :mana_cost
      t.float :cmc
      t.string :type_line
      t.string :primary_type
      t.json :subtypes
      t.text :oracle_text
      t.json :colors
      t.json :color_identity
      t.json :keywords
      t.string :power
      t.string :toughness
      t.string :loyalty
      t.string :rarity
      t.string :set_code
      t.string :set_name
      t.string :collector_number
      t.string :layout
      t.boolean :is_basic, default: false, null: false
      t.string :image_small
      t.string :image_normal
      t.string :image_large
      t.string :image_art_crop
      t.string :image_back
      t.json :legalities
      t.json :card_faces
      t.integer :arena_id
      t.string :scryfall_uri
      t.json :raw
      t.datetime :fetched_at

      t.timestamps
    end
    add_index :cards, :scryfall_id, unique: true
    add_index :cards, :name
    add_index :cards, :is_basic
  end
end
