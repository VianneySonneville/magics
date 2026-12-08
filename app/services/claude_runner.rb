require "open3"
require "tmpdir"

# Envoie une demande à Claude et renvoie une réponse JSON conforme au schéma donné.
#
#   data, usage = ClaudeRunner.new.call(system: "...", prompt: "...", schema: {...})
#
# Deux moteurs : l'API Anthropic si ANTHROPIC_API_KEY est défini, sinon Claude Code en local
# (`claude -p`, avec la connexion claude.ai de l'utilisateur). Forçable avec DECK_GENERATOR_BACKEND=api|claude_code.
class ClaudeRunner
  MODEL = "claude-opus-5-5".freeze
  CLAUDE_CODE_TIMEOUT = 600 # secondes

  class Error < StandardError; end

  def self.backend
    forced = ENV["DECK_GENERATOR_BACKEND"].to_s
    return forced.to_sym if %w[api claude_code].include?(forced)
    ENV["ANTHROPIC_API_KEY"].present? ? :api : :claude_code
  end

  def call(system:, prompt:, schema:)
    data, usage = self.class.backend == :api ? via_api(system, prompt, schema) : via_claude_code(system, prompt, schema)
    [data, usage.merge(backend: self.class.backend)]
  end

  private

  # ---- Moteur 1 : API Anthropic (clé dans .env) ----

  def via_api(system, prompt, schema)
    stream = Anthropic::Client.new.beta.messages.stream(
      model: MODEL,
      max_tokens: 32_000,
      betas: ["server-side-fallback-2026-07-01"],
      fallbacks: :default, # si le modèle refuse, l'API relance la requête sur un modèle de secours
      thinking: { type: "adaptive" },
      output_config: { effort: "high", format: { type: "json_schema", schema: schema } },
      system_: system,
      messages: [{ role: "user", content: prompt }]
    )
    message = stream.accumulated_message
    raise Error, "Claude a refusé la demande (#{message.stop_details&.category})." if message.stop_reason == :refusal
    raise Error, "Réponse tronquée (max_tokens atteint)." if message.stop_reason == :max_tokens

    text = message.content.select { |b| b.type == :text }.map(&:text).join
    [JSON.parse(text), { input_tokens: message.usage.input_tokens, output_tokens: message.usage.output_tokens }]
  rescue JSON::ParserError
    raise Error, "Réponse de Claude illisible."
  rescue Anthropic::Errors::AuthenticationError, Anthropic::Errors::PermissionDeniedError
    raise Error, "Clé API Anthropic invalide : vérifie ANTHROPIC_API_KEY dans le fichier .env."
  rescue Anthropic::Errors::RateLimitError
    raise Error, "Limite de requêtes Anthropic atteinte, réessaie dans un moment."
  rescue Anthropic::Errors::APIConnectionError
    raise Error, "Impossible de joindre l'API Anthropic (connexion)."
  rescue Anthropic::Errors::APIStatusError => e
    raise Error, "Erreur API Anthropic (#{e.status}) : #{e.message}"
  end

  # ---- Moteur 2 : Claude Code en mode non interactif ----

  def via_claude_code(system, prompt, schema)
    bin = claude_code_bin or
      raise Error, "Ni clé API (ANTHROPIC_API_KEY) ni Claude Code (commande `claude`) trouvés."
    cmd = [
      "timeout", CLAUDE_CODE_TIMEOUT.to_s, bin, "-p",
      "--output-format", "json",
      "--json-schema", schema.to_json,
      "--model", ENV.fetch("CLAUDE_CODE_MODEL", "opus"),
      "--effort", "high",
      "--tools", "",                 # aucun outil : Claude ne fait que raisonner sur les données fournies
      "--strict-mcp-config",         # pas de serveurs MCP
      "--no-session-persistence",
      "--system-prompt", system
    ]
    env = { "ANTHROPIC_API_KEY" => nil } # utilise la connexion claude.ai de Claude Code
    out, err, status = Dir.mktmpdir("magics-claude") do |dir|
      # dossier vide : aucun CLAUDE.md ni réglage de projet n'est chargé
      Open3.capture3(env, *cmd, stdin_data: prompt, chdir: dir)
    end
    raise Error, "Claude Code n'a pas répondu en #{CLAUDE_CODE_TIMEOUT / 60} minutes." if status.exitstatus == 124

    result = JSON.parse(out) rescue nil
    unless status.success? && result && !result["is_error"] && result["structured_output"].is_a?(Hash)
      detail = result&.dig("result").presence || err.presence || out
      raise Error, "Claude Code a échoué : #{detail.to_s.strip[0, 400]}"
    end
    usage = result["usage"] || {}
    [result["structured_output"],
     { input_tokens: usage["input_tokens"].to_i + usage["cache_read_input_tokens"].to_i + usage["cache_creation_input_tokens"].to_i,
       output_tokens: usage["output_tokens"].to_i, duration_s: (result["duration_ms"].to_i / 1000.0).round }]
  end

  def claude_code_bin
    [ENV["CLAUDE_CODE_BIN"], File.expand_path("~/.local/bin/claude")].compact.find { |p| File.executable?(p) } ||
      ENV["PATH"].to_s.split(":").map { |d| File.join(d, "claude") }.find { |p| File.executable?(p) }
  end
end
