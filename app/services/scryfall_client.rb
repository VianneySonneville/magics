require "net/http"
require "json"

# Client minimal pour l'API Scryfall (https://scryfall.com/docs/api).
# Scryfall demande un User-Agent, un header Accept et ~100 ms entre deux requêtes.
class ScryfallClient
  BASE = "https://api.scryfall.com".freeze
  HEADERS = { "User-Agent" => "MagicsLocalDeckBuilder/1.0", "Accept" => "application/json" }.freeze
  DELAY = 0.12

  class Error < StandardError; end

  # Jusqu'à 75 identifiants par appel. Renvoie { "data" => [...], "not_found" => [...] }.
  def collection(scryfall_ids)
    post("/cards/collection", { identifiers: scryfall_ids.map { |id| { id: id } } })
  end

  def card(scryfall_id)
    get("/cards/#{URI.encode_www_form_component(scryfall_id)}")
  end

  def search(query, **params)
    get("/cards/search", { q: query, **params })
  end

  private

  def get(path, params = {})
    uri = URI(BASE + path)
    uri.query = URI.encode_www_form(params)
    request(Net::HTTP::Get.new(uri, HEADERS))
  end

  def post(path, body)
    req = Net::HTTP::Post.new(URI(BASE + path), HEADERS.merge("Content-Type" => "application/json"))
    req.body = body.to_json
    request(req)
  end

  def request(req, attempt = 0)
    uri = req.uri
    res = Net::HTTP.start(uri.host, uri.port, use_ssl: true, read_timeout: 60) { |http| http.request(req) }
    sleep DELAY
    if res.code == "429" && attempt < 4
      sleep(attempt + 1)
      return request(req, attempt + 1)
    end
    raise Error, "Scryfall #{res.code}: #{res.body.to_s[0, 300]}" unless res.is_a?(Net::HTTPSuccess)
    JSON.parse(res.body)
  end
end
