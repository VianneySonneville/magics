# Récupère sur Scryfall la version française (nom, type, texte, image) des cartes en base.
# Une requête de recherche couvre ~20 cartes (par oracle_id) ; on préfère l'impression française
# de la même édition, sinon celle qui a la meilleure image.
class ScryfallFrench
  CHUNK = 20
  IMAGE_RANK = { "highres_scan" => 0, "lowres" => 1 }.freeze

  # Types principaux, pour les cartes dont Scryfall n'a pas la ligne de type imprimée en français.
  TYPE_WORDS = {
    "Legendary" => "légendaire", "Basic" => "de base", "Snow" => "neigeuse", "Tribal" => "tribal", "Kindred" => "parenté",
    "Land" => "Terrain", "Creature" => "Créature", "Planeswalker" => "Planeswalker", "Battle" => "Bataille",
    "Instant" => "Éphémère", "Sorcery" => "Rituel", "Artifact" => "Artefact", "Enchantment" => "Enchantement"
  }.freeze

  # scope : cartes à traiter (par défaut, celles qui n'ont pas encore été vérifiées)
  def initialize(force: false, client: ScryfallClient.new, on_progress: nil, scope: nil)
    @force = force
    @scope = scope
    @client = client
    @on_progress = on_progress
  end

  def call
    scope = @scope || (@force ? Card.all : Card.where(fr_checked_at: nil))
    cards_by_oracle = scope.where.not(oracle_id: nil).group_by(&:oracle_id)
    oracle_ids = cards_by_oracle.keys
    done = translated = 0
    oracle_ids.each_slice(CHUNK) do |ids|
      prints = fetch_french(ids).group_by { |c| c["oracle_id"] || c.dig("card_faces", 0, "oracle_id") }
      Card.transaction do
        ids.each do |oid|
          cards_by_oracle[oid].each do |card|
            fr = pick(prints[oid], card)
            card.update_columns(french_attributes(fr, card).merge(fr_checked_at: Time.current))
            translated += 1 if fr
          end
        end
      end
      done += ids.size
      @on_progress&.call(done, oracle_ids.size)
    end
    { checked: oracle_ids.size, translated: translated }
  end

  private

  def fetch_french(oracle_ids)
    query = "lang:fr (#{oracle_ids.map { |id| "oracleid:#{id}" }.join(' or ')})"
    results = []
    page = 1
    loop do
      json = @client.search(query, unique: "prints", order: "released", dir: "desc", page: page)
      results.concat(json["data"] || [])
      break unless json["has_more"]
      page += 1
    end
    results
  rescue ScryfallClient::Error => e
    return [] if e.message.start_with?("Scryfall 404") # aucune impression française
    raise
  end

  def pick(prints, card)
    return nil if prints.blank?
    prints.min_by do |p|
      [p["set"] == card.set_code ? 0 : 1, IMAGE_RANK.fetch(p["image_status"], 2)]
    end
  end

  def french_attributes(fr, card)
    return { name_fr: nil, type_line_fr: nil, oracle_text_fr: nil, image_fr_normal: nil, image_fr_back: nil } unless fr

    faces = fr["card_faces"] || []
    front = faces.first || fr
    name = fr["printed_name"] || faces.map { |f| f["printed_name"] }.compact.join(" // ").presence
    type = fr["printed_type_line"] || faces.map { |f| f["printed_type_line"] }.compact.join(" // ").presence
    text = fr["printed_text"] || faces.map { |f| f["printed_text"] }.compact.join("\n//\n").presence
    good_image = IMAGE_RANK.key?(fr["image_status"])
    {
      name_fr: name,
      type_line_fr: type || translate_type(card.type_line),
      oracle_text_fr: text,
      image_fr_normal: good_image ? (fr.dig("image_uris", "normal") || front.dig("image_uris", "normal")) : nil,
      image_fr_back: good_image ? faces[1]&.dig("image_uris", "normal") : nil
    }
  end

  def translate_type(type_line)
    main, sub = type_line.to_s.split(" — ", 2)
    words = main.to_s.split.map { |w| TYPE_WORDS[w] || w }
    # « Legendary Creature » -> « Créature légendaire » : le nom du type passe devant les adjectifs
    types, adjectives = words.partition { |w| w.match?(/\A[[:upper:]]/) }
    [(types + adjectives).join(" "), sub].compact.join(" — ")
  end
end
