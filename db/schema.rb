# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_09_100000) do
  create_table "cards", force: :cascade do |t|
    t.string "scryfall_id"
    t.string "oracle_id"
    t.string "name"
    t.string "printed_name"
    t.string "lang"
    t.string "mana_cost"
    t.float "cmc"
    t.string "type_line"
    t.string "primary_type"
    t.json "subtypes"
    t.text "oracle_text"
    t.json "colors"
    t.json "color_identity"
    t.json "keywords"
    t.string "power"
    t.string "toughness"
    t.string "loyalty"
    t.string "rarity"
    t.string "set_code"
    t.string "set_name"
    t.string "collector_number"
    t.string "layout"
    t.boolean "is_basic", default: false, null: false
    t.string "image_small"
    t.string "image_normal"
    t.string "image_large"
    t.string "image_art_crop"
    t.string "image_back"
    t.json "legalities"
    t.json "card_faces"
    t.integer "arena_id"
    t.string "scryfall_uri"
    t.json "raw"
    t.datetime "fetched_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "name_fr"
    t.string "type_line_fr"
    t.text "oracle_text_fr"
    t.string "image_fr_normal"
    t.string "image_fr_back"
    t.datetime "fr_checked_at"
    t.index ["is_basic"], name: "index_cards_on_is_basic"
    t.index ["name"], name: "index_cards_on_name"
    t.index ["scryfall_id"], name: "index_cards_on_scryfall_id", unique: true
  end

  create_table "collection_items", force: :cascade do |t|
    t.string "scryfall_id"
    t.string "csv_name"
    t.integer "quantity", default: 1, null: false
    t.string "foil"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "source", default: "csv", null: false
    t.integer "profile_id", null: false
    t.index ["profile_id", "scryfall_id"], name: "index_collection_items_on_profile_id_and_scryfall_id", unique: true
    t.index ["profile_id"], name: "index_collection_items_on_profile_id"
    t.index ["scryfall_id"], name: "index_collection_items_on_scryfall_id"
  end

  create_table "deck_cards", force: :cascade do |t|
    t.integer "deck_id", null: false
    t.integer "card_id", null: false
    t.integer "quantity", default: 1, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["card_id"], name: "index_deck_cards_on_card_id"
    t.index ["deck_id", "card_id"], name: "index_deck_cards_on_deck_id_and_card_id", unique: true
    t.index ["deck_id"], name: "index_deck_cards_on_deck_id"
  end

  create_table "decks", force: :cascade do |t|
    t.string "name"
    t.text "description"
    t.string "format", default: "standard"
    t.text "strategy"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "profile_id", null: false
    t.json "analysis"
    t.datetime "analyzed_at"
    t.boolean "validated", default: false, null: false
    t.index ["profile_id"], name: "index_decks_on_profile_id"
  end

  create_table "profiles", force: :cascade do |t|
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_profiles_on_name", unique: true
  end

  add_foreign_key "collection_items", "profiles"
  add_foreign_key "deck_cards", "cards"
  add_foreign_key "deck_cards", "decks"
  add_foreign_key "decks", "profiles"
end
