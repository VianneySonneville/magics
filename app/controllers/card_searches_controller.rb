# Recherche de cartes sur Scryfall (nom français ou anglais) pour l'ajout manuel à la collection.
class CardSearchesController < ApplicationController
  def show
    q = params[:q].to_s.strip
    return render(json: []) if q.size < 2

    json = ScryfallClient.new.search("#{q} game:arena", include_multilingual: true, unique: "cards", order: "name")
    render json: json["data"].first(30).map { |c| search_result(c) }
  rescue ScryfallClient::Error => e
    return render(json: []) if e.message.start_with?("Scryfall 404") # aucun résultat
    render json: { error: e.message }, status: :bad_gateway
  end

  private

  def search_result(c)
    front = c["card_faces"]&.first || c
    owned = current_profile.collection_items.joins(:card).where(cards: { name: c["name"] }).sum(:quantity)
    {
      scryfall_id: c["id"], name: c["name"], printed_name: c["printed_name"] || front["printed_name"],
      lang: c["lang"], set_code: c["set"], set_name: c["set_name"], rarity: c["rarity"],
      mana_cost: c["mana_cost"] || front["mana_cost"], type_line: c["printed_type_line"] || c["type_line"],
      image: (c["image_uris"] || front["image_uris"] || {})["normal"], owned: owned
    }
  end
end
