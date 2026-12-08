class DecksController < ApplicationController
  before_action :set_deck, only: %i[show edit update destroy duplicate]

  def index
    @decks = Deck.order(updated_at: :desc).includes(deck_cards: :card)
  end

  def show
    @groups = @deck.deck_cards.includes(:card).sort_by { |dc| [dc.card.cmc, dc.card.name] }
                   .group_by { |dc| dc.card.primary_type }
  end

  def new
    @deck = Deck.new(name: "Nouveau deck", format: "standard")
    render :builder
  end

  def edit
    render :builder
  end

  def create
    @deck = Deck.new(deck_params)
    save_deck
  end

  def update
    @deck.assign_attributes(deck_params)
    save_deck
  end

  def destroy
    @deck.destroy
    redirect_to decks_path, notice: "Deck « #{@deck.name} » supprimé : ses cartes sont de nouveau disponibles."
  end

  def duplicate
    copy = @deck.dup
    copy.name = "#{@deck.name} (copie)"
    copy.save!
    @deck.deck_cards.each { |dc| copy.deck_cards.create!(card_id: dc.card_id, quantity: dc.quantity) }
    redirect_to edit_deck_path(copy), notice: "Copie créée. Attention : les cartes sont maintenant comptées deux fois."
  end

  # POST /decks/generate  (JSON)
  def generate
    p = params.permit(:archetype, :format, :tribes, :synergy, :land_count, :extra, :deck_id, colors: [],
                      locked: %i[name quantity])
    result = DeckGenerator.new(
      colors: p[:colors], tribes: p[:tribes], synergy: p[:synergy], archetype: p[:archetype],
      format: p[:format], land_count: p[:land_count], extra: p[:extra],
      locked: p[:locked] || [], exclude_deck_id: p[:deck_id]
    ).call
    render json: result
  rescue ClaudeRunner::Error => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  # POST /decks/improve  (JSON)
  def improve
    p = params.permit(:format, :archetype, :goal, :deck_id, :max_swaps, diagnostics: [], cards: %i[name quantity])
    result = DeckImprover.new(
      cards: p[:cards] || [], format: p[:format], archetype: p[:archetype], diagnostics: p[:diagnostics] || [],
      goal: p[:goal], deck_id: p[:deck_id], max_swaps: p[:max_swaps].presence || 6
    ).call
    render json: result
  rescue ClaudeRunner::Error => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  private

  def set_deck
    @deck = Deck.find(params[:id])
  end

  def deck_params
    params.require(:deck).permit(:name, :description, :format, :strategy)
  end

  def save_deck
    cards = params.require(:deck).fetch(:cards, []).map { |c| c.permit(:scryfall_id, :quantity).to_h.symbolize_keys }
    Deck.transaction do
      @deck.save!
      @deck.replace_cards!(cards)
    end
    render json: { id: @deck.id, url: edit_deck_path(@deck), message: "Deck enregistré (#{@deck.total_cards} cartes)." }
  rescue ActiveRecord::RecordInvalid => e
    render json: { error: e.record.errors.full_messages.to_sentence }, status: :unprocessable_entity
  end
end
