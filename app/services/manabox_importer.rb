require "csv"

# Importe un export CSV de ManaBox dans la table collection_items.
# Colonnes attendues (ManaBox) : Name, Set code, ..., Quantity, ManaBox ID, Scryfall ID, ...
class ManaboxImporter
  class Error < StandardError; end

  def initialize(csv_text, profile:, mode: :replace)
    @profile = profile
    @text = csv_text.to_s.dup.force_encoding("UTF-8").delete_prefix("﻿")
    @mode = mode.to_sym
  end

  def call
    rows = CSV.parse(@text, headers: true)
    raise Error, "CSV vide" if rows.empty?
    headers = rows.headers.compact
    id_col = find_col(headers, "Scryfall ID", "scryfall_id") or
      raise Error, "Colonne « Scryfall ID » introuvable. Colonnes trouvées : #{headers.join(', ')}"
    qty_col = find_col(headers, "Quantity", "Qty", "Count")
    name_col = find_col(headers, "Name")
    foil_col = find_col(headers, "Foil")

    agg = Hash.new { |h, k| h[k] = { qty: 0 } }
    rows.each do |r|
      id = r[id_col].to_s.strip
      next if id.empty?
      e = agg[id]
      e[:qty] += (qty_col ? r[qty_col].to_i : 1).clamp(1, 999)
      e[:name] ||= r[name_col] if name_col
      e[:foil] ||= r[foil_col] if foil_col
    end

    CollectionItem.transaction do
      # « Remplacer » ne supprime que ce qui vient d'un CSV : les cartes ajoutées à la main sont conservées.
      @profile.collection_items.where(source: "csv").delete_all if @mode == :replace
      agg.each do |id, e|
        item = @profile.collection_items.find_or_initialize_by(scryfall_id: id)
        if item.persisted? && item.source == "manual" && @mode == :replace
          item.quantity = 0 # la carte est maintenant dans le CSV : le CSV fait foi
        end
        item.source = "csv"
        item.quantity = (item.persisted? ? item.quantity : 0) + e[:qty]
        item.csv_name = e[:name]
        item.foil = e[:foil]
        item.save!
      end
    end
    { rows: rows.size, unique: agg.size, total: agg.values.sum { |e| e[:qty] } }
  end

  private

  def find_col(headers, *candidates)
    norm = ->(s) { s.to_s.downcase.gsub(/[^a-z]/, "") }
    candidates.each do |c|
      h = headers.find { |x| norm.(x) == norm.(c) }
      return h if h
    end
    nil
  end
end
