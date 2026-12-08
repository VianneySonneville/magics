class CreateCollectionItems < ActiveRecord::Migration[8.1]
  def change
    create_table :collection_items do |t|
      t.string :scryfall_id
      t.string :csv_name
      t.integer :quantity, default: 1, null: false
      t.string :foil

      t.timestamps
    end
    add_index :collection_items, :scryfall_id, unique: true
  end
end
