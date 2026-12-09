# La collection regroupée par nom de carte (plusieurs impressions d'une même carte comptent ensemble),
# avec le nombre d'exemplaires réservés par les decks VALIDÉS et le nombre encore disponibles.
# Les decks en brouillon ne réservent rien (draft_in les signale seulement).
#
#   CollectionIndex.new(profile: profil, exclude_deck_id: 3).entries
#
# exclude_deck_id : deck dont l'utilisation est ignorée (celui qu'on est en train de modifier).
class CollectionIndex
  UNLIMITED = 99 # terrains de base : illimités sur Arena

  Entry = Struct.new(
    :name, :printed_name, :scryfall_id, :mana_cost, :cmc, :type_line, :primary_type, :subtypes,
    :oracle_text, :colors, :color_identity, :keywords, :power, :toughness, :loyalty, :rarity,
    :set_code, :set_name, :image_small, :image_normal, :image_back, :legalities, :is_basic,
    :owned, :used, :available, :used_in, :draft_in, :scryfall_uri,
    :name_fr, :type_line_fr, :oracle_text_fr, :image_fr_normal, :image_fr_back,
    keyword_init: true
  )

  def initialize(profile:, exclude_deck_id: nil)
    @profile = profile
    @exclude_deck_id = exclude_deck_id.presence&.to_i
  end

  def entries
    @entries ||= build
  end

  def by_name
    @by_name ||= entries.index_by(&:name)
  end

  def as_json(*)
    entries.map do |e|
      h = e.to_h
      h[:legalities] = h[:legalities].to_h.slice(*Card::ARENA_FORMATS.keys)
      h
    end
  end

  private

  def build
    owned_by_sid = @profile.collection_items.pluck(:scryfall_id, :quantity).to_h
    cards = Card.where(scryfall_id: owned_by_sid.keys).or(Card.basics).to_a

    used = usage_by_name(validated: true)
    drafts = usage_by_name(validated: false)
    groups = cards.group_by(&:name)
    groups.map do |name, printings|
      # Impression de référence : celle qui a une image, en priorité celle qu'on possède le plus.
      ref = printings.select(&:image_normal).max_by { |c| owned_by_sid[c.scryfall_id].to_i } || printings.first
      basic = printings.any?(&:is_basic)
      owned = basic ? UNLIMITED : printings.sum { |c| owned_by_sid[c.scryfall_id].to_i }
      u = used[name] || { total: 0, decks: [] }
      dr = drafts[name] || { total: 0, decks: [] }
      Entry.new(
        name: name,
        printed_name: printings.map(&:printed_name).compact.first,
        scryfall_id: ref.scryfall_id,
        mana_cost: ref.mana_cost, cmc: ref.cmc, type_line: ref.type_line, primary_type: ref.primary_type,
        subtypes: ref.subtypes || [], oracle_text: ref.oracle_text, colors: ref.colors || [],
        color_identity: ref.color_identity || [], keywords: ref.keywords || [],
        power: ref.power, toughness: ref.toughness, loyalty: ref.loyalty, rarity: ref.rarity,
        set_code: ref.set_code, set_name: ref.set_name,
        image_small: ref.image_small, image_normal: ref.image_normal, image_back: ref.image_back,
        legalities: ref.legalities || {}, is_basic: basic, scryfall_uri: ref.scryfall_uri,
        owned: owned, used: u[:total], used_in: u[:decks], draft_in: dr[:decks],
        name_fr: printings.map(&:name_fr).compact.first || printings.map(&:printed_name).compact.first,
        type_line_fr: ref.type_line_fr || printings.map(&:type_line_fr).compact.first,
        oracle_text_fr: ref.oracle_text_fr || printings.map(&:oracle_text_fr).compact.first,
        image_fr_normal: ref.image_fr_normal || printings.map(&:image_fr_normal).compact.first,
        image_fr_back: ref.image_fr_back,
        available: basic ? UNLIMITED : [owned - u[:total], 0].max
      )
    end.sort_by(&:name)
  end

  def usage_by_name(validated:)
    rel = DeckCard.joins(:card, :deck).where(decks: { profile_id: @profile.id, validated: validated })
    rel = rel.where.not(deck_id: @exclude_deck_id) if @exclude_deck_id
    rows = rel.group("cards.name", "decks.id", "decks.name").sum(:quantity)
    rows.each_with_object({}) do |((card_name, deck_id, deck_name), qty), acc|
      e = (acc[card_name] ||= { total: 0, decks: [] })
      e[:total] += qty
      e[:decks] << { id: deck_id, name: deck_name, quantity: qty }
    end
  end
end
