# Profils sans mot de passe : chaque profil a sa propre collection et ses propres decks.
# Les cartes (cache Scryfall) restent partagées.
class CreateProfiles < ActiveRecord::Migration[8.1]
  def up
    create_table :profiles do |t|
      t.string :name, null: false
      t.timestamps
    end
    add_index :profiles, :name, unique: true

    add_reference :collection_items, :profile, foreign_key: true
    add_reference :decks, :profile, foreign_key: true

    now = Time.current
    execute "INSERT INTO profiles (name, created_at, updated_at) VALUES ('ecto', #{quote(now)}, #{quote(now)})"
    ecto_id = select_value("SELECT id FROM profiles WHERE name = 'ecto'")
    execute "UPDATE collection_items SET profile_id = #{ecto_id}"
    execute "UPDATE decks SET profile_id = #{ecto_id}"

    change_column_null :collection_items, :profile_id, false
    change_column_null :decks, :profile_id, false

    remove_index :collection_items, :scryfall_id
    add_index :collection_items, %i[profile_id scryfall_id], unique: true
    add_index :collection_items, :scryfall_id
  end

  def down
    remove_index :collection_items, %i[profile_id scryfall_id]
    remove_index :collection_items, :scryfall_id
    add_index :collection_items, :scryfall_id, unique: true
    remove_reference :decks, :profile, foreign_key: true
    remove_reference :collection_items, :profile, foreign_key: true
    drop_table :profiles
  end

  private

  def quote(v) = connection.quote(v)
end
