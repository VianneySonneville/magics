class DecksController < ApplicationController
  before_action :set_deck, only: %i[show edit update destroy duplicate]

  def index
    @decks = current_profile.decks.order(updated_at: :desc).includes(deck_cards: :card)
  end

  def show
    @groups = @deck.deck_cards.includes(:card).sort_by { |dc| [dc.card.cmc, dc.card.name] }
                   .group_by { |dc| dc.card.primary_type }
  end

  def new
    @deck = current_profile.decks.new(name: "Nouveau deck", format: "")
    # « Ma version » : nouveau deck généré à partir d'un deck existant (ses cartes restent disponibles ici).
    @variant_of = current_profile.decks.find_by(id: params[:variant_of])
    render :builder
  end

  def edit
    render :builder
  end

  def create
    @deck = current_profile.decks.new(deck_params)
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
    copy.analysis = copy.analyzed_at = nil
    copy.validated = false
    copy.save!
    @deck.deck_cards.each { |dc| copy.deck_cards.create!(card_id: dc.card_id, quantity: dc.quantity) }
    redirect_to edit_deck_path(copy), notice: "Copie créée en brouillon : ses cartes ne sont pas réservées tant qu'elle n'est pas validée."
  end

  # POST /decks/generate  (JSON)
  def generate
    p = params.permit(:archetype, :format, :tribes, :synergy, :land_count, :extra, :deck_id, colors: [],
                      locked: %i[name quantity], inspiration: %i[name quantity])
    result = DeckGenerator.new(
      colors: p[:colors], tribes: p[:tribes], synergy: p[:synergy], archetype: p[:archetype],
      format: p[:format], land_count: p[:land_count], extra: p[:extra],
      locked: p[:locked] || [], inspiration: p[:inspiration] || [], exclude_deck_id: p[:deck_id],
      profile: current_profile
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
      goal: p[:goal], deck_id: p[:deck_id], max_swaps: p[:max_swaps].presence || 6,
      profile: current_profile
    ).call
    render json: result
  rescue ClaudeRunner::Error => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  # POST /decks/analyze  (JSON) — analyse détaillée ; enregistrée sur le deck s'il existe.
  def analyze
    p = params.permit(:format, :archetype, :deck_id, diagnostics: [], cards: %i[name quantity])
    result = DeckAnalyzer.new(
      cards: p[:cards] || [], format: p[:format], archetype: p[:archetype], diagnostics: p[:diagnostics] || [],
      deck_id: p[:deck_id], profile: current_profile
    ).call
    deck = current_profile.decks.find_by(id: p[:deck_id])
    deck&.update_columns(analysis: result[:analysis], analyzed_at: Time.current)
    render json: result.merge(analyzed_at: deck&.analyzed_at)
  rescue ClaudeRunner::Error => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  private

  def set_deck
    @deck = current_profile.decks.find(params[:id])
  end

  def deck_params
    params.require(:deck).permit(:name, :description, :format, :strategy, :validated)
  end

  def save_deck
    cards = params.require(:deck).fetch(:cards, []).map { |c| c.permit(:scryfall_id, :quantity).to_h.symbolize_keys }
    conflicts = []
    Deck.transaction do
      @deck.save!
      @deck.replace_cards!(cards)
      # Valider réserve les cartes : impossible si d'autres decks validés en utilisent déjà une partie.
      if @deck.validated? && (conflicts = @deck.availability_conflicts).any?
        @deck.update_column(:validated, false)
      end
    end
    status = @deck.validated? ? "validé : ses cartes sont réservées" : "en brouillon"
    message = "Deck enregistré #{status} (#{@deck.total_cards} cartes)."
    if conflicts.any?
      message = "Deck enregistré en brouillon : impossible de le valider, cartes déjà réservées par d'autres decks " \
                "validés : #{conflicts.join(', ')}."
    end
    render json: { id: @deck.id, url: edit_deck_path(@deck), message: message, validated: @deck.validated?,
                   warning: conflicts.any? }
  rescue ActiveRecord::RecordInvalid => e
    render json: { error: e.record.errors.full_messages.to_sentence }, status: :unprocessable_entity
  end
end
