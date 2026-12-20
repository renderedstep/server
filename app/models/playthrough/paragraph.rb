# WHAT THE PLAYER WROTE FOR ONE TURN OF A GAME THEY NARRATE.
#
# In a game the player narrates (`Playthrough#player_narrates?`) the game picks
# the protagonist's act and tells it in the engine's own words, and the player
# writes the paragraph. This is that paragraph, kept BESIDE the turn's `Scene`
# and never in it: the scene keeps the engine's account and this row the
# player's, so both survive.
#
# PROSE AND NOTHING ELSE. No rule and no prompt reads it. The engine writes the
# row (`Playthrough::Session#write_paragraph!`, through the extension), refuses
# one for a scene the game did not choose, and reads none of it back; a later
# prompt is told the engine's fact for the turn instead. So there is nothing
# here for the engine to guard: the paragraph moves no row.
#
# CHECKED, NEVER ENFORCED. `audit` is what `Story::Audit`'s existing checks
# found when the paragraph was read in the scene's place
# (`Story::Audit.paragraph`), kept as `Note`s and shown to the player beside
# it. A flagged paragraph is kept as written: a player may contradict the facts,
# and saying so is all the game does about it. A rewrite clears the audit (the
# engine does that) and the session checks the new words again.
#
# WHOSE IT IS is the game's player, read through the game; the browser's games
# belong to nobody, which is to say to the owner, who plays them.
#
# BESIDE IT, THE REQUEST IT STANDS IN FOR. The engine builds the request a
# narrator would have been sent for the turn, sends nothing, and copies it onto
# this row when the paragraph is kept: `requests` holds one entry per pass
# (`{purpose, prompt_digest, request}`, `narration` or `arrival` and then
# `ending` on the turn that closed the story) and `prompt_digest` the act's
# digest, computed as `Playthrough::PromptVersion.for_chat` computes it. So a
# paragraph is a reference written against the very request a model would have
# answered; `Playthrough::Paragraph::Export` is what reads that.
#
# WHAT IT MAY BE USED FOR is `consent`, a closed set the engine also knows
# (`narrates::Consent`): `none` is kept for its game alone, `owner` is the
# owner's own paragraph for a private reference set. Nothing but
# `Playthrough::Session#write_paragraph!` picks it, and it picks `owner` only
# for a game with no player. ELIGIBLE asks both -- the word and a game with no
# player -- so an invited player's paragraph is never in a set, whatever word a
# row carries, until a per-player opt-in exists.
#
# WRITING MODE KEEPS ITS ROWS HERE TOO. In a game a model narrates and no
# invited player plays, the owner may keep, edit or rewrite a model's draft of
# any paragraph of the log (`Playthrough::Session#revise_paragraph!`, through
# the engine's `revise_paragraph`). `revision` says which of the three (`kept`
# stores a copy of the draft's words); NULL is a paragraph written in a game
# the player narrates. The scene keeps the draft, and the draft is what a later
# prompt is told: the owner's words steer no model. A KEPT DRAFT IS A MODEL'S
# WORDS, so it is never eligible for a reference set of the owner's prose.
#
# ONE ROW PER GAME, SCENE AND AUTHOR, AND PERSON. An opening scene is shared by
# every game of its story, so a lookup of "the paragraph for this scene" is
# scoped to the game and to `character_id: nil` (`.for_scenes`).
#
# A PERSON'S LINE IS A ROW WITH `character_id`. A conversation is two model
# passes: the person answers as themselves (`interactions.action`), then the
# narrator writes the paragraph around the answer. In writing mode the owner
# may keep, edit or rewrite that answer as a line of its own
# (`Playthrough::Session#revise_line!`, through the engine's `revise_line`):
# one row per game, scene and person (`.lines`), beside the scene's paragraph
# and never read as it. The interaction keeps the answer as the model wrote
# it, as the scene keeps its draft. A line answers a person's request, not a
# narrator's, so it is never in a reference set of the owner's paragraphs.
class Playthrough::Paragraph < ApplicationRecord
  self.table_name = "playthrough_paragraphs"

  # WHO WROTE IT. Only the player today; the column is there so a narrator's
  # paragraph for the same scene can sit beside it later.
  AUTHORS = %w[player].freeze

  # WHAT THE PLAYER LET IT BE USED FOR, the engine's words. `none` is the
  # column's default and every paragraph's until something says otherwise.
  NONE = "none".freeze
  OWNER = "owner".freeze
  CONSENTS = [ NONE, OWNER ].freeze

  # WHAT THE OWNER DID WITH A MODEL'S DRAFT, the engine's words
  # (`narrates::Revise`). NULL is a paragraph written in a game the player
  # narrates, which no draft stood behind.
  KEPT = "kept".freeze
  REVISIONS = [ KEPT, "edited", "rewritten" ].freeze

  # The revisions whose words are the owner's own, and NULL for a paragraph
  # the player wrote outright -- every row but a kept draft. Spelled out
  # rather than `where.not(revision: KEPT)`, which SQL would read as dropping
  # the NULL rows too.
  OWN_WORDS = [ nil, *(REVISIONS - [ KEPT ]) ].freeze

  # WHY THE ENGINE KEPT NO WORDS, IN THE PLAYER'S. The engine's own message
  # names its rows ("no words were given for scene 48 in playthrough 7"),
  # which is a log line and not copy; the page reads these instead, keyed by
  # the engine's kind of refusal. A kind not here is said in the engine's
  # message, as before.
  REFUSALS = {
    "no_words" => "the box was empty",
    "no_draft" => "there is no model's draft of that turn in this game to revise",
    "not_chosen" => "that turn is not one the game chose, so it takes no paragraph",
    "invited" => "only the owner's own games keep their words",
    "wrong_mode" => "this game is not one the player narrates"
  }.freeze

  # The reason a revision or a paragraph was not kept, for the page.
  def self.refusal(error) = REFUSALS.fetch(error.kind, error.message)

  belongs_to :playthrough, inverse_of: :paragraphs
  belongs_to :scene, inverse_of: :paragraphs
  belongs_to :character, optional: true
  has_one :player, through: :playthrough

  validates :author, inclusion: { in: AUTHORS }, uniqueness: { scope: [ :playthrough_id, :scene_id, :character_id ] }
  validates :text, presence: true
  validates :consent, inclusion: { in: CONSENTS }
  validates :revision, inclusion: { in: REVISIONS }, allow_nil: true

  # THE PARAGRAPHS A PRIVATE REFERENCE SET MAY HOLD: the owner's, in a game no
  # invited player plays, with the request they stand in for on the row, and
  # the words the owner's own -- never a model's draft they kept, and never a
  # person's line, which stands in for no narrator's request (the engine keeps
  # none beside one; this says so rather than leaning on that).
  scope :eligible, lambda {
    where(consent: OWNER, author: "player", revision: OWN_WORDS, character_id: nil)
      .where.not(requests: nil)
      .joins(:playthrough).where(playthroughs: { player_id: nil })
  }

  # THE SCENES' OWN PARAGRAPHS, keyed by scene: the rows a log shows under its
  # turns, a person's line (`character_id`) left out.
  scope :for_scenes, -> { where(character_id: nil) }

  # THE PEOPLE'S LINES: what the owner did with what a person said on a
  # conversation turn, one per game, scene and person.
  scope :lines, -> { where.not(character_id: nil) }

  # THE PARAGRAPHS THE PLAYER WROTE IN A GAME THEY NARRATE, the only ones a
  # verdict judges in the model's place (`Playthrough::Feedback.record`): a
  # revised draft leaves the verdict on the draft, which the scene still holds.
  scope :written, -> { for_scenes.where(revision: nil) }

  # The consent a paragraph written in `playthrough` is kept with: the owner's
  # for a game nobody was invited to, nothing for any other.
  def self.consent_for(playthrough) = playthrough.player.nil? ? OWNER : NONE

  # WHETHER A GAME GETS THE WRITING-MODE CONTROLS: one a model narrates that
  # no invited player plays. The engine refuses every other game anyway
  # (`invited`, `no_draft`); this only keeps a page from offering what would be
  # refused.
  def self.writing?(playthrough) = playthrough.player.nil? && !playthrough.player_narrates?

  # WHETHER A SCENE OF THE LOG HOLDS A MODEL'S DRAFT the owner may revise: words
  # on it, and none of them the engine's own (`Scene#engine_authored?`) -- the
  # Ruby reading of the engine's `narrates::draft`, which decides.
  def self.draft?(scene) = scene.description.present? && !scene.engine_authored?

  # WHAT EACH PERSON SAID IN A SCENE OF THE LOG, as a model wrote it: the
  # first exchange with each person (`interactions.action`), in the order
  # they answered, and none whose answer is blank -- the Ruby reading of the
  # engine's `narrates::reply`, which decides. A turn whose narration failed
  # still has them: the person answered before the narrator ran.
  def self.replies(scene)
    scene.interactions.sort_by(&:id).uniq(&:character_id).select { |interaction| interaction.action.present? }
  end

  def eligible? = consent == OWNER && author == "player" && revision != KEPT && character_id.nil? &&
                  requests.present? && playthrough.player.nil?

  # Whether the row is what the owner did with a model's draft, rather than a
  # paragraph written in a game they narrate.
  def revised? = !revision.nil?

  # The requests a narrator would have been sent for the turn, in the order a
  # narrated game sends them; empty for a turn played before they were kept.
  def would_ask = Array(requests)

  # The request for the turn's own act (`narration` or `arrival`), the one
  # `prompt_digest` is the digest of.
  def act_request = would_ask.first

  # ONE THING THE CHECK FOUND, in the words the player is shown: the check's
  # code, its headline, and the line of evidence that convicts it.
  Note = Data.define(:code, :headline, :evidence)

  # What the check found, or nil when the paragraph has not been checked.
  def notes
    return nil if audit.nil?

    Array(audit["flags"]).map { |flag| Note.new(code: flag["code"], headline: flag["headline"], evidence: flag["evidence"]) }
  end

  def checked? = !audit.nil?
end
