# A LINE TO THE MAKER: the owner directing the story from inside play.
#
# A line typed in the play box that begins with `//` is a direction, not a
# move. `Playthrough::Session#accept!` catches it before the grammar's slash
# handling ever sees it, and it becomes one of these rows instead of a
# `Playthrough::Command`: no turn is played, no job is enqueued, and NO MODEL IS
# ASKED ANYTHING -- the line never reaches the narrator. It is recorded, handed
# to whatever reads the letterbox (`Letterbox`), and answered later, by whatever
# changes the world, through `rake maker:answer`. The input stays open: lines
# after it play as normal while it waits.
#
# WHAT A ROW IS.
#   text           the words after the `//`, as typed
#   scene          the scene the player stood in when they typed it, which is
#                  where the log draws it (and so the room it was said in)
#   channel        which door it came through: `direction` is the play box.
#                  A string and not a flag, so a second door can join it
#                  without a migration; nothing else writes one yet.
#   status         `pending` until it is answered, then `answered`
#   reply_kind     one of `KINDS`, the closed set an answer must pick from
#   reply_words    the answer's own words
#   reply_quote    the words it quotes: the new words of a `done`, the earlier
#                  decision a `clash` is with
#   press          the button the owner pressed on the reply, one of the
#                  kind's `BUTTONS`
#
# THE GAME BRANCHES ON THE KIND, NEVER ON THE WORDS. This is the project's
# standing rule applied to the Maker: an answer picks a kind from a set the app
# closed, and everything the page does with it -- which lead it is drawn under,
# which buttons it offers -- is a table here keyed on that kind. The words are
# drawn and nothing reads them. A press is the same thing in the other
# direction: a submitted record out of the kind's closed set, never prose
# parsed, so whatever reads it next reads a record.
#
# ONLY IN A GAME NOBODY WAS INVITED TO. The Maker changes the owner's world, and
# the letterbox wakes whatever acts on it; an invited player's line is not
# that, and is never caught here (`.taken_in?`) -- it goes to the grammar
# exactly as it always did.
#
# THE OWNER'S OWN WORDS, so kept like `RefusedLine`: never packaged
# (`Playthrough::SqlitePackage::NEVER_PACKAGED`) and never in a dump of rows a
# request is built from (`Playthrough::Requests::SKIPPED`,
# `EngineVectors::Records::SKIPPED`).
class Playthrough::MakerLine < ApplicationRecord
  self.table_name = "playthrough_maker_lines"

  # A refusal of an answer or a press the row cannot take: already answered,
  # not yet answered, already pressed, or a button its kind does not offer.
  class Refused < StandardError; end

  # WHAT MAKES A TYPED LINE A DIRECTION. Two slashes, so it can never be one of
  # the grammar's own slash commands (`Playthrough::Grammar::SLASH`).
  MARKER = "//".freeze

  DIRECTION = "direction".freeze
  CHANNELS = [ DIRECTION ].freeze

  PENDING = "pending".freeze
  ANSWERED = "answered".freeze
  STATUSES = [ PENDING, ANSWERED ].freeze

  # THE CLOSED SET AN ANSWER PICKS FROM.
  #   done    the world changed; the words quote what is new
  #   noted   kept for the scenes ahead; nothing in front of you changed
  #   queued  it needs a build, which is work of its own
  #   clash   it contradicts an earlier decision, quoted; nothing changed
  #   cannot  it cannot be done from here; nothing changed
  KINDS = %w[done noted queued clash cannot].freeze

  # THE KINDS THAT MUST QUOTE: a `done` quotes the new words it applied, a
  # `clash` the decision it is with. An answer of either kind with nothing to
  # quote is refused rather than drawn half-said.
  QUOTED = %w[done clash].freeze

  # THE BUTTONS EACH KIND OFFERS, and the only presses a row will take. A kind
  # with none offers none. Two more join `done` once there is a checkpoint to go
  # back to; they are not offered before they can mean anything.
  BUTTONS = {
    "done" => %w[undo carry_on],
    "clash" => %w[keep_old take_new both]
  }.freeze

  LABELS = {
    "undo" => "Undo",
    "carry_on" => "Carry on",
    "keep_old" => "Keep old",
    "take_new" => "Take new",
    "both" => "Both"
  }.freeze

  # WHAT THE PAGE SAYS AROUND AN ANSWER'S WORDS, by kind: the app's copy, the
  # same whatever the words are. `lead` before the words, `prompt` after them.
  LEADS = {
    "done" => "Done.",
    "noted" => "Noted for the scenes ahead:",
    "queued" => "That needs a build:",
    "clash" => "This clashes with what you decided:",
    "cannot" => "I cannot do that from here:"
  }.freeze
  PROMPTS = {
    "queued" => "I have queued it. Keep playing.",
    "clash" => "Keep old, take new, or both?"
  }.freeze

  # WHAT STANDS UNDER A LINE NOBODY HAS ANSWERED YET.
  WAITING = "The Maker is reading this.".freeze

  belongs_to :playthrough, inverse_of: :maker_lines
  belongs_to :scene, optional: true

  validates :request_token, presence: true, length: { maximum: 128 }
  validates :text, presence: true
  validates :channel, inclusion: { in: CHANNELS }
  validates :status, inclusion: { in: STATUSES }
  validates :reply_kind, inclusion: { in: KINDS }, if: :answered?
  validates :reply_kind, absence: true, unless: :answered?
  validates :reply_words, presence: true, if: :answered?
  validates :reply_quote, presence: true, if: -> { answered? && reply_kind.in?(QUOTED) }
  validate :press_is_offered

  scope :directions, -> { where(channel: DIRECTION) }

  # WHETHER A TYPED LINE IS ADDRESSED TO THE MAKER.
  def self.direction?(line) = line.to_s.strip.start_with?(MARKER)

  # WHETHER A GAME TAKES DIRECTIONS: one nobody was invited to.
  def self.taken_in?(playthrough) = playthrough.player.nil?

  # A `//` line, kept. The words after the marker are the line; a marker with
  # nothing after it says nothing, so it answers nil and writes nothing, as a
  # blank line does. A SUBMISSION IS ITS TOKEN AND ITS TEXT, as a command's is
  # (`Playthrough::Command`): a resend of one submit is one line, and the
  # letterbox hears of it once.
  def self.accept!(playthrough, line, request_token)
    text = line.to_s.strip.delete_prefix(MARKER).strip
    return nil if text.empty?

    maker_line = create_or_find_by!(playthrough: playthrough, request_token: request_token, text: text) do |row|
      row.channel = DIRECTION
      row.scene = playthrough.current_scene
    end
    Letterbox.post(maker_line) if maker_line.previously_new_record?
    maker_line
  end

  def pending? = status == PENDING
  def answered? = status == ANSWERED

  # THE ANSWER, written once: a kind out of `KINDS`, its words, and the quote a
  # `QUOTED` kind must carry. An answer that does not fit is refused with the
  # validation's own words and nothing is written; a line already answered is
  # refused, because its answer is a record and so is any press on it.
  def answer!(kind:, words:, quote: nil)
    raise Refused, "line #{id} is already answered" if answered?

    self.status = ANSWERED
    self.reply_kind = kind.to_s
    self.reply_words = words.to_s.strip.presence
    self.reply_quote = quote.to_s.strip.presence
    self.answered_at = Time.current
    save!
    self
  rescue ActiveRecord::RecordInvalid
    restore_attributes
    raise
  end

  # THE BUTTONS THIS ANSWER'S KIND OFFERS, pressed or not.
  def buttons = answered? ? BUTTONS.fetch(reply_kind, []) : []

  # THE BUTTONS STILL TO PRESS: the kind's, until one is pressed.
  def offered = press.nil? ? buttons : []

  # THE OWNER'S PRESS, kept as a record and posted to the letterbox like the
  # line was, so whatever reads it hears the press without a reload of anything.
  def press!(button)
    button = button.to_s
    raise Refused, "line #{id} is not answered yet" unless answered?
    raise Refused, "line #{id} already has a press: #{LABELS.fetch(press, press)}" if press
    raise Refused, "a #{reply_kind} answer offers no #{button.inspect}" unless buttons.include?(button)

    update!(press: button, pressed_at: Time.current)
    Letterbox.post_press(self)
    self
  end

  def lead = LEADS[reply_kind]
  def prompt = PROMPTS[reply_kind]

  # WHERE THE PLAY PAGE DRAWS A NEW LINE before anything else is redrawn: the
  # foot of the log (`playthroughs/_turn_log`), which is where the scene it was
  # typed in stands until a turn lands after it.
  LOG = "log_entries".freeze

  # THE PLAY PAGE, TOLD. A new line is appended to the log; an answer or a
  # press replaces the line where it stands. Over the cable the page already
  # listens on, so it changes without a reload -- and by the line's own element,
  # never the whole log, so a turn narrating at the same moment is not
  # overwritten by it.
  def broadcast_drawn!
    Turbo::StreamsChannel.broadcast_append_to(playthrough, target: LOG, partial: "playthroughs/maker_line",
                                                           locals: { maker_line: self })
  end

  def broadcast_redrawn!
    Turbo::StreamsChannel.broadcast_replace_to(playthrough, target: ActionView::RecordIdentifier.dom_id(self),
                                                            partial: "playthroughs/maker_line",
                                                            locals: { maker_line: self })
  end

  private

  def press_is_offered
    return if press.nil? || buttons.include?(press)

    errors.add(:press, "is not one of the buttons a #{reply_kind || 'pending'} line offers")
  end
end
