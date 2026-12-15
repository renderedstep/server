# THE PROSE ROUTE: a turn's streamed prose written by a Claude model through
# the owner's local Claude hub, opt-in, and every other call left alone.
#
# OFF UNLESS `TA_PROSE_ROUTE=hub`. Unset (or `off`), a turn is exactly what it
# was: every call on OpenRouter's rotation. On, the calls that stream and carry
# no schema -- the narration of a turn, the story's ending, talk's narrator
# pass -- are asked of `TA_PROSE_MODEL` (default `DEFAULT_MODEL`) at the hub
# first, and the app's own rotation stands behind it. The schema'd calls,
# System One and the local reader do not move. The engine's half is
# `ext/renderedstep/src/prose.rs`, which says how the split is made and why the
# receipts stay true; this file is what Ruby reads off the environment and
# hands it (`.document`, in `Playthrough::RustEngine.models`).
#
# THE HUB is CLIProxyAPI on this machine, the same one `claude` reaches through
# `ANTHROPIC_BASE_URL`: an OpenAI-style `/v1/chat/completions` that takes a
# bearer from its own `access.api-keys`. `TA_PROSE_HUB_URL` is its `/v1` base
# (default `DEFAULT_URL`); `TA_PROSE_HUB_KEY` is the key, read from the
# environment like `OPENROUTER_API_KEY` (in a deployed copy, its secrets file).
# The key is never logged or printed: the document that carries it is the same
# one `.models` already says never to log.
#
# WHAT EVERY REQUEST TO THE HUB CARRIES, `.body`, in play and on the bench alike
# (`RubyLLM::Providers::ClaudeHub`, the bench's `claude_hub:` arm):
#
#   reasoning_effort          `TA_PROSE_EFFORT`, default `none`. The hub's
#                             Claude models think before they write unless told
#                             not to, and the thinking is not streamed: on the
#                             owner's own narrator requests Haiku's first word
#                             came after 3.75 s with it and 0.32 to 0.52 s
#                             without it. SONNET 5.5 CANNOT BE TOLD NOT TO
#                             through the hub: the hub turns `none` into
#                             `thinking: disabled`, which that model refuses
#                             with a 400 (it wants `between_tools`, which the
#                             hub does not pass on), so every call fails. On it,
#                             set `low` -- the least it accepts, first word
#                             about 3.0 s against 3.5 s at `minimal` and 3.9 s
#                             with nothing sent (measured 2026-12-15).
#   max_tokens                A cap and not a failure: an answer that reaches it
#                             ends `finish_reason: "length"` with what it wrote.
#                             The longest of those requests' answers was 320
#                             tokens; `MAX_TOKENS` leaves wide room over that,
#                             including the few hundred a `low` effort thinks.
#
# A PROMPT IS JUDGED ON THE MODEL THAT SERVES IT (AGENTS.md, EVALUATION.md).
# Every baseline taken before this route existed is another model's, so the
# route is turned on in a copy only once a Claude baseline exists, taken with
# `rake eval:prompt MODELS=claude_hub:<model>`.
module ProseRoute
  ROUTE_VARIABLE = "TA_PROSE_ROUTE".freeze
  MODEL_VARIABLE = "TA_PROSE_MODEL".freeze
  URL_VARIABLE = "TA_PROSE_HUB_URL".freeze
  KEY_VARIABLE = "TA_PROSE_HUB_KEY".freeze
  EFFORT_VARIABLE = "TA_PROSE_EFFORT".freeze

  # The one value that turns the route on.
  HUB = "hub".freeze
  OFF = "off".freeze

  DEFAULT_MODEL = "claude-haiku-5-5".freeze
  DEFAULT_URL = "http://127.0.0.1:8317/v1".freeze

  MAX_TOKENS = 1024

  # The efforts the hub's OpenAI-style endpoint reads, least first.
  EFFORTS = %w[none minimal low medium high].freeze
  DEFAULT_EFFORT = "none".freeze

  # A route, or an effort, somebody asked for by a name this app does not
  # have. Raised rather than read as the default: a copy that meant to play on
  # Claude and quietly played on Mistral would be measured, and judged, as the
  # wrong model.
  class Unknown < StandardError; end

  def self.on?
    value = ENV[ROUTE_VARIABLE].to_s.strip
    return false if value.empty? || value == OFF
    return true if value == HUB

    raise Unknown, "#{ROUTE_VARIABLE}=#{value} is not a prose route: set it to #{HUB}, or unset it"
  end

  def self.model = ENV[MODEL_VARIABLE].presence&.strip || DEFAULT_MODEL

  def self.url = (ENV[URL_VARIABLE].presence&.strip || DEFAULT_URL).chomp("/")

  def self.key = ENV[KEY_VARIABLE].presence

  def self.effort
    value = ENV[EFFORT_VARIABLE].presence&.strip || DEFAULT_EFFORT
    return value if EFFORTS.include?(value)

    raise Unknown, "#{EFFORT_VARIABLE}=#{value} is not an effort the hub reads: one of #{EFFORTS.join(", ")}"
  end

  # What every request to the hub carries, beside the engine's own body.
  def self.body = { reasoning_effort: effort, max_tokens: MAX_TOKENS }

  # The models document's `prose` part, or nil when the route is off. Holds
  # the key: never log it. A route that is on with no key still goes to the
  # hub, which refuses it, so the turn fails in words that name the key rather
  # than quietly playing on another model.
  def self.document
    return nil unless on?

    { url: "#{url}/chat/completions", key: key, model: model, body: body }
  end
end
