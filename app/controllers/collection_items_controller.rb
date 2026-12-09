# Ajout / modification / suppression manuelle de cartes dans la collection.
class CollectionItemsController < ApplicationController
  def index
    items = current_profile.collection_items.where(source: "manual").includes(:card).order(updated_at: :desc)
    render json: items.map { |i| item_json(i) }
  end

  def create
    sid = params.require(:scryfall_id)
    qty = params[:quantity].to_i.clamp(1, 99)
    card = Card.find_by(scryfall_id: sid) || Card.upsert_from_scryfall!(ScryfallClient.new.card(sid))
    ScryfallFrench.new(scope: Card.where(id: card.id)).call if card.fr_checked_at.nil?

    item = current_profile.collection_items.find_or_initialize_by(scryfall_id: card.scryfall_id)
    item.source = "manual" unless item.persisted?
    item.csv_name ||= card.name
    item.quantity = item.quantity.to_i * (item.persisted? ? 1 : 0) + qty
    item.save!
    render json: item_json(item.reload).merge(message: "#{card.reload.display_name} ajoutée (#{item.quantity} exemplaire(s)).")
  rescue ScryfallClient::Error => e
    render json: { error: "Scryfall : #{e.message}" }, status: :bad_gateway
  end

  def update
    item = current_profile.collection_items.find(params[:id])
    qty = params[:quantity].to_i
    qty.positive? ? item.update!(quantity: qty.clamp(1, 99)) : item.destroy!
    render json: { ok: true }
  end

  def destroy
    current_profile.collection_items.find(params[:id]).destroy!
    render json: { ok: true }
  end

  private

  def item_json(i)
    c = i.card
    { id: i.id, scryfall_id: i.scryfall_id, quantity: i.quantity, source: i.source,
      name: c&.name, name_fr: c&.name_fr, set_code: c&.set_code, image: c&.image_fr_normal || c&.image_normal }
  end
end
