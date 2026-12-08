# Récupère depuis Scryfall les données (coût, types, rareté, images...) de chaque carte
# de la collection, par lots de 75, puis s'assure que les terrains de base existent.
class ScryfallSync
  # État partagé de la dernière synchro (process unique en local).
  STATUS = { running: false, phase: nil, done: 0, total: 0, error: nil, not_found: [], finished_at: nil }
  LOCK = Mutex.new

  def self.status = LOCK.synchronize { STATUS.dup }
  def self.update(**h) = LOCK.synchronize { STATUS.merge!(h) }

  def initialize(force: false, client: ScryfallClient.new, log: nil)
    @force = force
    @client = client
    @log = log
  end

  def call
    ids = CollectionItem.pluck(:scryfall_id)
    ids -= Card.pluck(:scryfall_id) unless @force
    self.class.update(running: true, phase: "Données des cartes", done: 0, total: ids.size, error: nil, not_found: [])
    not_found = []
    ids.each_slice(75) do |batch|
      json = @client.collection(batch)
      Card.transaction { json["data"].each { |c| Card.upsert_from_scryfall!(c) } }
      not_found.concat(Array(json["not_found"]).map { |n| n["id"] })
      self.class.update(done: STATUS[:done] + batch.size, not_found: not_found)
      @log&.call(STATUS[:done], ids.size)
    end
    ensure_basic_lands!
    translate!
    self.class.update(running: false, phase: nil, finished_at: Time.current)
    { fetched: ids.size - not_found.size, not_found: not_found }
  rescue => e
    self.class.update(running: false, error: e.message)
    raise
  end

  private

  # Version française (nom, type, texte, image) des cartes pas encore traitées.
  def translate!
    self.class.update(phase: "Traduction française", done: 0, total: 0)
    ScryfallFrench.new(force: @force, client: @client, on_progress: lambda { |d, t|
      self.class.update(done: d, total: t)
      @log&.call(d, t)
    }).call
  end

  # Les terrains de base sont gratuits et illimités sur Arena.
  def ensure_basic_lands!
    have = Card.basics.pluck(:name)
    (Card::BASIC_LANDS - have).each do |name|
      json = @client.search(%(!"#{name}" game:arena), order: "released", dir: "desc")
      Card.upsert_from_scryfall!(json["data"].first) if json["data"]&.any?
    rescue ScryfallClient::Error
      next # ex. Wastes absent : on ignore
    end
  end
end
