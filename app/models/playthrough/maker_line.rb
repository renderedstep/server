# A LINE TO THE MAKER: the owner directing the story, or thinking it through,
# from inside play.
#
# THREE DOORS, ONE RECORD. Every line the owner sends the Maker is one of these
# rows, whichever way it came in, and `channel` says which:
#
#   direction  a line typed in the play box that begins with `//`, or one sent
#              from the chat panel that does. Do this. Answered out of the five
#              direction kinds.
#   chat       a message sent from the chat panel. Think with me. Answered with
#              `talk`: prose, and at most one proposed direction.
#   session    the panel's sit-down switch: "sit down" or "stand up", posted so
#              whatever answers can hold its other work while the owner plays.
#              Wants no answer; drawn as a one-line notice.
#
# None of them is a move. `Playthrough::Session#accept!` catches a `//` line
# before the grammar's slash handling ever sees it, and the panel never reaches
# the grammar at all: no turn is played, no job is enqueued, and NO MODEL IS
# ASKED ANYTHING -- a line never reaches the narrator. It is recorded, handed to
# whatever reads the letterbox (`Letterbox`), and answered later, by whatever
# changes the world, through `rake maker:answer`. Play goes on while it waits.
#
# THE PANEL DRAWS THE ROWS; THE STORY DOES NOT. The panel's thread draws every
# line of the game, from either door, with its answer and its buttons. The
# story's log draws none of them, a `//` direction included: the owner asked
# for the story to be the story ("Why are my conversations with the maker
# inserted as turns in the story?"), so `#places` is the thread alone.
#
# WHAT A ROW IS.
#   text            the words after the `//`, or the message, as typed; for a
#                   session line, which move (`SEATS`)
#   scene           the scene the player stood in when they sent it, which is
#                   where the log draws a direction (and so the room it was said in)
#   channel         which door it came through, one of `CHANNELS`
#   status          `pending` until it is answered, then `answered`; a session
#                   line is `posted`, because nothing answers it
#   reply_kind      one of the channel's `ANSWERS`, the closed set an answer
#                   must pick from
#   reply_words     the answer's own words
#   reply_quote     the words it quotes: the new words of a `done`, the earlier
#                   decision a `clash` is with
#   reply_proposal  the one direction a `talk` answer proposes, if any
#   proposed_in     on a direction the owner made by pressing "Make it so", the
#                   line whose answer proposed it -- the decision's pointer back
#                   to the talk it came out of
#   press           the button the owner pressed on the reply, one of the
#                   kind's `BUTTONS`
#   press_reply     the Maker's short acknowledgement of that press
#   context         on a line sent from the pane, what the owner's screen said
#                   as it went -- sizes, colour scheme, home-screen app, the
#                   session replay saved with it (`Context`); null otherwise
#
# THE GAME BRANCHES ON THE KIND, NEVER ON THE WORDS. This is the project's
# standing rule applied to the Maker: an answer picks a kind from a set the app
# closed, and everything the page does with it -- which lead it is drawn under,
# which buttons it offers -- is a table here keyed on that kind. The words are
# drawn and nothing reads them. A press is the same thing in the other
# direction: a submitted record out of the kind's closed set, never prose
# parsed, so whatever reads it next reads a record. "Make it so" is the one
# press that does more than record itself: it submits the proposal's sentence
# as a new direction, which then takes the ordinary path. A brainstorm decides
# nothing until it is pressed.
#
# ONLY IN A GAME NOBODY WAS INVITED TO. The Maker changes the owner's world, and
# the letterbox wakes whatever acts on it; an invited player's line is not
# that, and is never caught here (`.taken_in?`) -- it goes to the grammar
# exactly as it always did, and the page draws no panel.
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
  CHAT = "chat".freeze
  SESSION = "session".freeze
  CHANNELS = [ DIRECTION, CHAT, SESSION ].freeze

  PENDING = "pending".freeze
  ANSWERED = "answered".freeze
  POSTED = "posted".freeze
  STATUSES = [ PENDING, ANSWERED, POSTED ].freeze

  # THE CLOSED SET AN ANSWER PICKS FROM, by the door the line came through.
  # A direction:
  #   done    the world changed; the words quote what is new
  #   noted   kept for the scenes ahead; nothing in front of you changed
  #   queued  it needs a build, which is work of its own
  #   clash   it contradicts an earlier decision, quoted; nothing changed
  #   cannot  it cannot be done from here; nothing changed
  # A chat message:
  #   talk    prose, and optionally one proposed direction (`reply_proposal`)
  # A session line has none: nothing answers it.
  ANSWERS = {
    DIRECTION => %w[done noted queued clash cannot],
    CHAT => %w[talk]
  }.freeze
  KINDS = ANSWERS.values.flatten.freeze

  # THE KINDS THAT MUST QUOTE: a `done` quotes the new words it applied, a
  # `clash` the decision it is with. An answer of either kind with nothing to
  # quote is refused rather than drawn half-said.
  QUOTED = %w[done clash].freeze

  # THE KIND THAT MAY PROPOSE a direction, and the only one.
  PROPOSING = "talk".freeze

  # THE BUTTONS EACH KIND OFFERS, and the only presses a row will take. A kind
  # with none offers none, and a `talk` offers its two only when it proposed
  # something. Two more join `done` where there is a checkpoint to go back to
  # (`GOING_BACK`); they are not offered before they can mean anything.
  BUTTONS = {
    "done" => %w[undo carry_on],
    "clash" => %w[keep_old take_new both],
    "talk" => %w[make_it_so not_yet]
  }.freeze

  # THE PRESSES THAT PUT THE GAME BACK, on a `done`: each names which of
  # `Playthrough::Checkpoint.here_and_door` it goes back to, as of when the line
  # was said. "From here" goes back to the turn just before the line. A
  # changed room's words show from the next arrival there, so "From the door"
  # goes back to the turn just before this room's arrival -- walking back in
  # tells the changed room afresh. The restore is the driver's
  # (`Playthrough::Session#press!`); nothing waits on the Maker.
  GOING_BACK = { "from_the_door" => 1, "from_here" => 0 }.freeze

  LABELS = {
    "undo" => "Undo",
    "carry_on" => "Carry on",
    "from_the_door" => "From the door",
    "from_here" => "From here",
    "keep_old" => "Keep old",
    "take_new" => "Take new",
    "both" => "Both",
    "make_it_so" => "Make it so",
    "not_yet" => "Not yet"
  }.freeze

  # THE PRESS THAT SUBMITS A DIRECTION: the proposal's sentence, as typed.
  MAKE_IT_SO = "make_it_so".freeze

  # THE PRESSES THAT ASK THE MAKER TO CHANGE SOMETHING, so the line shows it
  # waiting until the Maker says it is done (`#acknowledge_press!`). The rest
  # change nothing -- carry on, keep old, not yet -- or carry their own answer,
  # as "Make it so" does on the direction it makes. Any press may still be
  # acknowledged; these are the ones that are seen to wait for it.
  ASKING = %w[undo take_new both].freeze

  # WHAT THE PAGE SAYS AROUND AN ANSWER'S WORDS, by kind: the app's copy, the
  # same whatever the words are. `lead` before the words, `prompt` after them.
  # A `talk` has neither: it is the Maker's own prose and nothing else.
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

  # WHAT STANDS UNDER A LINE NOBODY HAS ANSWERED YET, and under a press that
  # asked for something nobody has acknowledged, with how long ago it was sent
  # (`.since`), which the page keeps ticking (`since_controller.js`).
  WAITING = "The Maker is reading this.".freeze

  # HOW LONG AGO, in the words the waiting line uses. The page's script says
  # the same thing the same way as the minutes pass; this is what a render
  # says before it does, and what a page with no script keeps saying.
  def self.since(time, now = Time.current)
    minutes = ((now - time) / 60).floor
    return "just now" if minutes < 1
    return "#{minutes} min ago" if minutes < 60

    "#{minutes / 60} h #{minutes % 60} min ago"
  end

  # THE SIT-DOWN SWITCH. Each move is a session line of its own, so the record
  # of when the owner sat down to play is the rows; the switch's state is the
  # last one. `label` is the button, `notice` the line the thread draws. The
  # notice says what was SENT, not what anything did with it: the app cannot
  # see whether the Maker held its other work, only that it was told to.
  SIT_DOWN = "sit_down".freeze
  STAND_UP = "stand_up".freeze
  SEATS = {
    SIT_DOWN => { label: "Sit down",
                  notice: "You sat down to play. The Maker has been asked to hold its other work until you stand up." },
    STAND_UP => { label: "Stand up",
                  notice: "You stood up. The Maker may go back to its other work." }
  }.freeze

  belongs_to :playthrough, inverse_of: :maker_lines
  belongs_to :scene, optional: true
  belongs_to :proposed_in, class_name: "Playthrough::MakerLine", optional: true
  has_one :made, class_name: "Playthrough::MakerLine", foreign_key: :proposed_in_id, inverse_of: :proposed_in,
                 dependent: :nullify

  validates :request_token, presence: true, length: { maximum: 128 }
  validates :text, presence: true
  validates :text, inclusion: { in: SEATS.keys }, if: :session?
  validates :channel, inclusion: { in: CHANNELS }
  validates :status, inclusion: { in: STATUSES }
  validates :status, inclusion: { in: [ POSTED ] }, if: :session?
  validates :status, exclusion: { in: [ POSTED ] }, unless: :session?
  validate :kind_is_the_channels
  validates :reply_kind, absence: true, unless: :answered?
  validates :reply_words, presence: true, if: :answered?
  validates :reply_quote, presence: true, if: -> { answered? && reply_kind.in?(QUOTED) }
  validates :reply_proposal, absence: true, unless: -> { reply_kind == PROPOSING }
  validates :press_reply, absence: true, unless: :press
  validate :press_is_offered

  scope :directions, -> { where(channel: DIRECTION) }
  scope :seats, -> { where(channel: SESSION) }

  # WHETHER A TYPED LINE IS ADDRESSED TO THE MAKER AS A DIRECTION.
  def self.direction?(line) = line.to_s.strip.start_with?(MARKER)

  # WHETHER A GAME TAKES LINES TO THE MAKER: one nobody was invited to.
  def self.taken_in?(playthrough) = playthrough.player.nil?

  # WHETHER THE PLAY PAGE GIVES A GAME THE MAKER PANE (`playthroughs/_maker_panel`):
  # a game that takes lines, on a copy where a line reaches something --
  # a letterbox is named (`Letterbox.directory`). There the pane is the one
  # place the owner types to the Maker, about the story or the app, and
  # pocket-kit's feedback button is not drawn; on a copy with no letterbox
  # there is no pane, and the button stays.
  def self.paned?(playthrough) = taken_in?(playthrough) && Letterbox.directory.present?

  # A `//` line, kept. The words after the marker are the line; a marker with
  # nothing after it says nothing, so it answers nil and writes nothing, as a
  # blank line does. A SUBMISSION IS ITS TOKEN AND ITS TEXT, as a command's is
  # (`Playthrough::Command`): a resend of one submit is one line, and the
  # letterbox hears of it once. `context` is what the pane sent with it
  # (`Context`), kept only by the submit that writes the line.
  def self.accept!(playthrough, line, request_token, context: nil)
    keep!(playthrough, line.to_s.strip.delete_prefix(MARKER).strip, request_token, channel: DIRECTION,
                                                                                   context: context)
  end

  # A MESSAGE FROM THE CHAT PANE, kept: a chat line, or a direction when it
  # begins with `//`, so the owner never has to change inputs to act on what
  # was just agreed. Blank says nothing and answers nil.
  def self.say!(playthrough, line, request_token, context: nil)
    return accept!(playthrough, line, request_token, context: context) if direction?(line)

    keep!(playthrough, line.to_s.strip, request_token, channel: CHAT, context: context)
  end

  # WHETHER THE OWNER IS SITTING DOWN TO PLAY in this game: the last move of
  # the switch, or standing when there has been none.
  def self.seated?(playthrough) = playthrough.maker_lines.seats.order(:id).last&.text == SIT_DOWN

  # THE MOVE THE SWITCH OFFERS NEXT.
  def self.next_seat(playthrough) = seated?(playthrough) ? STAND_UP : SIT_DOWN

  # A PRESS OF THE SIT-DOWN SWITCH, kept and posted. The form names the move
  # rather than "toggle", so a double click or a resend cannot sit down and
  # stand up again: a move the switch is already in writes nothing and answers
  # nil, as does a move that is not one.
  def self.seat!(playthrough, move, request_token)
    move = move.to_s
    return nil unless SEATS.key?(move) && move == next_seat(playthrough)

    keep!(playthrough, move, request_token, channel: SESSION, status: POSTED)
  end

  def self.keep!(playthrough, text, request_token, channel:, status: PENDING, context: nil)
    return nil if text.empty?

    maker_line = create_or_find_by!(playthrough: playthrough, request_token: request_token, text: text) do |row|
      row.channel = channel
      row.status = status
      row.scene = playthrough.current_scene
      row.context = context
    end
    Letterbox.post(maker_line) if maker_line.previously_new_record?
    maker_line
  end
  private_class_method :keep!

  def direction? = channel == DIRECTION
  def chat? = channel == CHAT
  def session? = channel == SESSION

  def pending? = status == PENDING
  def answered? = status == ANSWERED

  # THE ANSWER, written once: a kind out of the channel's `ANSWERS`, its words,
  # the quote a `QUOTED` kind must carry, and the proposal only a `talk` may
  # make. An answer that does not fit is refused with the validation's own
  # words and nothing is written; a line already answered, or one nothing
  # answers, is refused, because its answer is a record and so is any press on it.
  def answer!(kind:, words:, quote: nil, proposal: nil)
    raise Refused, "line #{id} is already answered" if answered?
    raise Refused, "line #{id} is a #{text.tr('_', ' ')} and wants no answer" if session?

    self.status = ANSWERED
    self.reply_kind = kind.to_s
    self.reply_words = words.to_s.strip.presence
    self.reply_quote = quote.to_s.strip.presence
    self.reply_proposal = proposal.to_s.strip.presence
    self.answered_at = Time.current
    save!
    self
  rescue ActiveRecord::RecordInvalid
    restore_attributes
    raise
  end

  # THE BUTTONS THIS ANSWER'S KIND OFFERS, pressed or not. A `talk` that
  # proposed nothing offers none: there is nothing to make so.
  def buttons
    return [] unless answered?
    return [] if reply_kind == PROPOSING && reply_proposal.blank?

    BUTTONS.fetch(reply_kind, []) + (reply_kind == "done" ? GOING_BACK.keys : [])
  end

  # THE BUTTONS STILL TO PRESS: the kind's, until one is pressed -- and of the
  # going-back two, only those whose checkpoint is still on the game's own line,
  # so neither is offered before it can mean anything or after a restore has
  # left it behind. A press already kept stays valid whatever is offered now.
  def offered
    return [] if press

    buttons.select { |button| !GOING_BACK.key?(button) || checkpoint_for(button) }
  end

  # THE OWNER'S PRESS, kept as a record and posted to the letterbox like the
  # line was, so whatever reads it hears the press without a reload of anything.
  #
  # "MAKE IT SO" ALSO SUBMITS THE PROPOSAL as a new direction line, in the same
  # transaction, whose text is the proposal's sentence and whose `proposed_in`
  # is this line; it is posted like any line and takes the ordinary path. The
  # press and the line are written together or not at all.
  #
  # A PRESS THAT GOES BACK ("From here", "From the door") is kept here like any
  # other, and the restore it asks for is the driver's
  # (`Playthrough::Session#press!`): the block is handed the checkpoint, read
  # before anything moves, and the press is kept only once the block has put
  # the game back. A block that raises keeps nothing.
  def press!(button)
    button = button.to_s
    pressable!(button)
    yield checkpoint_for(button) if block_given? && GOING_BACK.key?(button)

    transaction do
      update!(press: button, pressed_at: Time.current)
      make_it_so! if button == MAKE_IT_SO
    end
    Letterbox.post_press(self)
    Letterbox.post(made) if made
    self
  end

  # RAISES `Refused`, having written nothing, for a press this line will not
  # take: on a line nobody has answered, a second press, or a button its
  # answer does not offer.
  def pressable!(button)
    button = button.to_s
    raise Refused, "line #{id} is not answered yet" unless answered?
    raise Refused, "line #{id} already has a press: #{LABELS.fetch(press, press)}" if press
    raise Refused, "a #{reply_kind} answer offers no #{button.inspect}" unless offered.include?(button)

    true
  end

  # THE CHECKPOINT A GOING-BACK PRESS PUTS THE GAME BACK AT, as of when the line
  # was said (`Playthrough::Checkpoint.here_and_door`), or nil for any other
  # press and for one with no checkpoint behind it.
  def checkpoint_for(button)
    index = GOING_BACK[button.to_s]
    Playthrough::Checkpoint.here_and_door(playthrough, created_at)[index] if index
  end

  # WHETHER A PRESS IS WAITING FOR THE MAKER to say it is done.
  def awaiting_press_reply? = press.in?(ASKING) && press_reply.nil?

  # THE MAKER'S ACKNOWLEDGEMENT OF A PRESS, written once: a short sentence that
  # says what the press did ("Undone: the kitchen has no window again."), so a
  # press that asked for something is seen to be done. Refused on a line with
  # no press, or one already acknowledged.
  def acknowledge_press!(words)
    raise Refused, "line #{id} has no press to acknowledge" if press.nil?
    raise Refused, "line #{id}'s press is already acknowledged" if press_reply

    words = words.to_s.strip
    raise Refused, "an acknowledgement needs words" if words.empty?

    update!(press_reply: words, press_replied_at: Time.current)
    self
  end

  def lead = LEADS[reply_kind]
  def prompt = PROMPTS[reply_kind]

  # THE ONE-LINE NOTICE A SESSION LINE IS DRAWN AS.
  def notice = SEATS.dig(text, :notice)

  # WHERE THE PLAY PAGE DRAWS A NEW LINE before anything else is redrawn: the
  # foot of the panel's thread (`playthroughs/_maker_panel`), for every line of
  # every channel. NEVER THE STORY'S LOG (`playthroughs/_turn_log`): the owner
  # reads the story as the story, and a word to the Maker is not part of it --
  # a `//` typed in the story's box is acknowledged there by a notice that goes
  # away (`play_controller.js`), and the line itself lives in the panel.
  THREAD = "maker_thread".freeze
  SEAT = "maker_seat".freeze

  # THE PLACES ON THE PAGE THIS LINE IS DRAWN: the thread, whatever its channel.
  def places = %i[thread]

  # ITS ELEMENT IN ITS PLACE, prefixed so it never collides with the plain
  # `dom_id` a redirect anchors on.
  def dom_id_in(_place = :thread) = ActionView::RecordIdentifier.dom_id(self, :thread)

  # THE PLAY PAGE, TOLD. A new line is appended to each of its places; an
  # answer or a press replaces it where it stands, in each. Over the cable the
  # page already listens on, so it changes without a reload -- and by the
  # line's own elements, never the whole log, so a turn narrating at the same
  # moment is not overwritten by it. A session line also redraws the switch.
  def broadcast_drawn!
    places.each do |place|
      Turbo::StreamsChannel.broadcast_append_to(playthrough, target: THREAD,
                                                             partial: "playthroughs/maker_line",
                                                             locals: { maker_line: self, place: place })
    end
    return unless session?

    Turbo::StreamsChannel.broadcast_replace_to(playthrough, target: SEAT, partial: "playthroughs/maker_seat",
                                                            locals: { playthrough: playthrough })
  end

  def broadcast_redrawn!
    places.each do |place|
      Turbo::StreamsChannel.broadcast_replace_to(playthrough, target: dom_id_in(place),
                                                              partial: "playthroughs/maker_line",
                                                              locals: { maker_line: self, place: place })
    end
  end

  private

  # The direction "Make it so" submits. Its token is this line's, and a line
  # takes one press, so it can be made once.
  def make_it_so!
    create_made!(playthrough: playthrough, request_token: "#{MAKE_IT_SO}-#{id}", text: reply_proposal,
                 channel: DIRECTION, status: PENDING, scene: playthrough.current_scene)
  end

  def kind_is_the_channels
    return unless answered?
    return if reply_kind.in?(ANSWERS.fetch(channel, []))

    errors.add(:reply_kind, "is not one a #{channel} line is answered with " \
                            "(#{ANSWERS.fetch(channel, []).join(', ').presence || 'none'})")
  end

  def press_is_offered
    return if press.nil? || buttons.include?(press)

    errors.add(:press, "is not one of the buttons a #{reply_kind || 'pending'} line offers")
  end
end
