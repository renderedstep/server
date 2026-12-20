# THE ONE WAY INTO THE TURN LOOP, for every front end.
#
# `Playthrough::Turn` is the loop. This is what stands between it and whatever
# the player is looking at: it starts a game, accepts a typed line, plays it,
# and turns how the turn ended into what the player is told. A front end hands
# it a line and a block, and renders what it answers. It owns its layout, its
# input and its transport and nothing else -- so the browser (`NarrationJob`,
# `PlaythroughsController`, `TurnsController`) keeps Turbo, the request and the
# cable, and every decision about the game or the words for an outcome lives
# here, once. What a front end needs and this does not answer is added here,
# never to the front end. `test/models/playthrough/session_test.rb` holds the
# guard: no front end constructs a `Playthrough::Turn` of its own.
#
# WHY "SESSION" AND NOT "DRIVER". It is one player's hold on one playthrough,
# for as long as they are typing into it, which is what a session is in every
# front end it serves; "driver" would describe the code, not the thing. The
# browser's cookie session is a different object and is not touched here.
#
# THE STREAM IS A PREVIEW; THE PERSISTED SCENE IS THE RECORD. The block receives
# prose as it is generated, and nothing more: the narrator's fallback words are
# never yielded, and a rotation yields both attempts' chunks. So a front end
# redraws the finished turn from `playthrough.turn_log` when `on_finish` is
# called, never from what streamed -- the browser does exactly that by
# replacing `#turn_log` from the records.
#
# It is plumbing. It makes no model call of its own and holds no prompt text:
# every call a turn makes is the loop's.
class Playthrough::Session
  # How a Play button ended: a new playthrough, or the sentence that says why a
  # story cannot be played. Exactly one is present.
  Start = Data.define(:playthrough, :refusal) do
    def started? = !playthrough.nil?
  end

  # WHAT THE PLAYER IS TOLD WHEN A TURN ENDS, whichever way it ended. `error` is
  # the app's own copy for a turn that did not finish or had no narrator,
  # `safety_notice` the crisis notice, `refusal` the engine's refusal. All three
  # empty is an ordinary finished turn.
  Ending = Data.define(:error, :safety_notice, :refusal) do
    def self.plain = new(error: nil, safety_notice: false, refusal: nil)
  end

  # WHERE A GAME STANDS BETWEEN TURNS, for a front end that is not looking at
  # the log: whether it is over, whether a turn is still in hand, and the saved
  # turn a player may have to resume or let go (`saved_turn`, a
  # `Playthrough::Command`, and `saved_action`, `:resume` or `:acknowledge`
  # or `:none` -- the same three states the play page draws). `running_turn`
  # is the command still in hand while `busy`, oldest first, so a front end
  # that reconnects mid-turn can find the turn it is waiting on. `finished` is
  # `Playthrough::EndNotice#finished` -- which goal ended a concluded story and
  # why this ending -- and nil for every other game.
  Standing = Data.define(:over, :ended, :finished, :busy, :saved_turn, :saved_action, :running_turn)

  # A ROUND OF A FIGHT THAT DID NOT END IT, which is the one completed turn
  # that writes no Scene and no refusal on purpose: the blows are the record,
  # and the one Scene comes when the fight closes (`Playthrough::Fight`).
  # `blows` are the round's, the party's first; `sentence` is the battle
  # panel's own line about them (`Playthrough::Battle#lead`). The browser draws
  # the panel off the same rows; a front end without one is told this.
  Round = Data.define(:blows, :sentence)

  # WHAT THE PLAYER WRITES A CHOSEN TURN'S PARAGRAPH FROM, in a game they
  # narrate, in the engine's own player-facing words (`Engine::facts_card`):
  # `act` is what the protagonist did, `found` what an arrival found, one fact
  # a line, `people` what the people there did, `tolls` what the world took,
  # `wounds` who was hit, and `ending` the story's closing words where the turn
  # ended it. `noticed` names what the turn noticed for the first time -- on
  # the way in, on a look, or on the time it spent in the room -- in the order
  # it did; `found` lists only noticed things, so the card never names one the
  # player has not noticed. `scene` is the turn's scene, the one the paragraph
  # is for.
  FactsCard = Data.define(:scene, :act, :found, :people, :tolls, :wounds, :ending, :noticed) do
    def self.from(document)
      new(scene: document.fetch("scene"), act: document.fetch("act"), found: document.fetch("found"),
          people: document.fetch("people"), tolls: document.fetch("tolls"), wounds: document.fetch("wounds"),
          ending: document["ending"], noticed: document.fetch("noticed"))
    end
  end

  # STARTING A GAME, which is the protagonist's arrival in the story's first
  # realized room. A story that has neither cannot be played, and the answer is
  # a refusal with the remedy, never an invented room or an invented person.
  # `player` files the game under whoever may play it over the API; the
  # browser starts games that belong to nobody. `mode` is how the game is told
  # (`Playthrough::MODES`), chosen here and kept for good; narrated unless the
  # player chose otherwise.
  def self.begin!(story, player: nil, mode: "narrated")
    location = opening_location(story)
    return Start.new(playthrough: nil, refusal: no_opening_location_message(story)) if location.nil?

    # AND A STORY WITH NO PLAYER CHARACTER IS NOT PLAYABLE EITHER, which is the
    # fix of 2026-09-05. A story whose cast nobody has marked `is_protagonist`
    # answers nil to `#protagonist` (`Story::Doctor`'s `:no_protagonist` has been
    # reporting it all along), and this line used to hand that nil straight to
    # `Playthrough.create!`, which accepts it, because `Playthrough#character` is
    # optional.
    #
    # The game that came out could be walked around and talked in and could not
    # PICK ANYTHING UP: the owner's playthrough 24 took a signet ring and a
    # key, read a perfect paragraph about pocketing both, and left them lying on
    # the floor. The engine refuses those lines now
    # (`Playthrough::Refusal`'s `:unplayable`), and this refuses the game.
    #
    # NO CHARACTER IS CREATED HERE, deliberately. `Story#create_character` is a
    # model call -- it invents a person, a name and a body -- and quietly
    # spending tokens inside a Play button is not a thing a button should do.
    # Where a story GETS its player character is a separate question and a
    # separate change; this only refuses to start a game without one, and says
    # the doctor's remedy for the worlds that already exist.
    return Start.new(playthrough: nil, refusal: no_protagonist_message(story)) if story.protagonist.nil?

    scene = opening_scene(story, location)
    playthrough = if mode == "player_narrates" || story.perception_profile
      started_by_the_engine(story, player: player, location: location, scene: scene, mode: mode)
    else
      Playthrough.create!(
        story: story,
        player: player,
        mode: mode,
        character: story.protagonist,
        current_location: location,
        current_scene: scene
      )
    end

    # THE PROTAGONIST ARRIVES NOW, and this is the only place that can say so.
    #
    # A world's opening arrival is written at world-building time and loaded out
    # of a seed file, so `Scene`'s after_create deliberately does not stamp the
    # visit for it -- stamping then would date the protagonist's presence to
    # whenever the file was seeded, and the first walk back into the opening room
    # would be narrated as a return after however long that was. Nobody was in
    # the room until this request.
    #
    # #73 dropped this call because the scene it created here stamped the visit
    # at exactly this moment, which made the two equivalent. That equivalence
    # does not survive the scene moving into the world, so the explicit stamp
    # comes back. It is also harmless on the fallback path below, where the
    # after_create has already written the same value.
    #
    # Stamped with the STORY's clock rather than with `Time.current`: the
    # protagonist arrives at the moment the story opens, which is the opening
    # arrival's own `story_timestamp`. Reaching for the wall clock here is the
    # defect `Location#time_since_last_visit` used to have, one layer up.
    location.mark_protagonist_visit!(story.clock)

    # AND THE OPENING IS AN ARRIVAL, so it is the game's first checkpoint
    # (`Playthrough::Checkpoint`): the place a restore can always go back to.
    # Every later one is taken after a turn (`Playthrough::RustEngine.turned!`).
    # Nobody else holds this game yet, so no lock is needed.
    Playthrough::Checkpoint.take!(playthrough, arrival: true)

    Start.new(playthrough: playthrough, refusal: nil)
  end

  # WHAT THE PLAYER IS TOLD ABOUT A TURN THAT RAISED, or nil when there is
  # nobody to tell. Exceptions are for the log; the player gets the app's own
  # copy, which makes no claim that effects rolled back.
  def self.ending_for(error, playthrough_id: nil)
    case error
    when ActiveRecord::RecordNotFound
      Rails.logger.info { "Narration skipped: playthrough #{playthrough_id} no longer exists" }
      nil
    when BaseAgent::CrisisResponseError
      Rails.logger.warn { "Narration intercepted: #{error.class}: #{error.message}" }
      Ending.new(error: nil, safety_notice: true, refusal: nil)
    when Playthrough::RustEngine::EngineError
      # The engine's own words: a turn it could not play is never played again
      # on Ruby, so the player is told what stopped it, as it said it.
      Ending.new(error: error.notice, safety_notice: false, refusal: nil)
    when *Playthrough::SetupNotice::FAILURES
      # Nothing here is internal: the install has no model to ask, and whoever
      # is running it can say so in one environment variable. Nothing was
      # narrated either -- the turn stopped at the call -- so this is the
      # unfinished copy and not the one a completed Scene gets.
      Rails.logger.error { "Narration unconfigured: #{error.class}: #{error.message}" }
      Ending.new(error: Playthrough::SetupNotice::UNFINISHED, safety_notice: false, refusal: nil)
    else
      # Ordinary provider failures after a committed action have already
      # completed with factual prose before reaching here.
      Rails.logger.error { "Narration failed: #{error.class}: #{error.message}" }
      Ending.new(error: Playthrough::TurnFailureNotice::MESSAGE, safety_notice: false, refusal: nil)
    end
  end

  attr_reader :playthrough

  def initialize(playthrough)
    @playthrough = playthrough
  end

  # A typed line, accepted in order. Nothing typed is not a turn, so a blank
  # line answers nil and writes nothing. The request token is what makes a
  # second submit of the same line a second turn rather than a redelivery of
  # the first; see `Playthrough::Command`.
  #
  # A GAME THAT BELONGS TO A PLAYER IS PAID FOR BEFORE IT IS PLAYED. The line is
  # accepted only inside `Player::Allowance#admit!`, which raises
  # `Player::Allowance::LimitReached` -- having written nothing and called
  # nothing -- when one more turn would not fit this month's limit. This is
  # the gate, and it is here, before the job that makes the model calls is
  # ever enqueued.
  #
  # A LINE TO THE MAKER IS NOT A TURN. In a game nobody was invited to, a line
  # beginning `//` is caught here, before the grammar's slash handling would
  # read it as a command, and answered as a `Playthrough::MakerLine` rather than
  # a `Playthrough::Command`: kept, posted to the letterbox, and never played,
  # so a front end enqueues nothing for it and no model hears it. A `//` with
  # nothing after it is nothing typed, and answers nil. The chat panel's own
  # door is `#talk_to_maker!`.
  def accept!(line, request_token = nil)
    line = line.to_s.strip
    return nil if line.empty?

    token = request_token.presence || SecureRandom.uuid
    if Playthrough::MakerLine.direction?(line) && Playthrough::MakerLine.taken_in?(playthrough)
      return Playthrough::MakerLine.accept!(playthrough, line, token)
    end
    return Playthrough::Command.accept!(playthrough, line, token) if playthrough.player.nil?

    playthrough.player.allowance.admit! { Playthrough::Command.accept!(playthrough, line, token) }
  end

  # A MESSAGE TO THE MAKER FROM THE CHAT PANEL, which is a conversation rather
  # than a move: kept as a `chat` maker line and posted to the letterbox, or as
  # a direction when it begins with `//` (`Playthrough::MakerLine.say!`). It
  # never reaches the grammar, plays nothing and asks no model anything. Answers
  # nil, having written nothing, for a blank line or a game somebody was
  # invited to, which has no panel. `context` is what the front end's screen
  # said as it was sent (`Playthrough::MakerLine::Context`), kept on the line.
  def talk_to_maker!(line, request_token = nil, context: nil)
    return nil unless Playthrough::MakerLine.taken_in?(playthrough)

    Playthrough::MakerLine.say!(playthrough, line, request_token.presence || SecureRandom.uuid, context: context)
  end

  # THE SIT-DOWN SWITCH, pressed: `move` is `sit_down` or `stand_up`, kept as a
  # `session` maker line and posted so whatever answers the Maker's lines can
  # hold its other work while the owner plays. Answers nil, having written
  # nothing, for a move the switch is already in, a move that is not one, or a
  # game somebody was invited to (`Playthrough::MakerLine.seat!`).
  def switch_seat!(move, request_token = nil)
    return nil unless Playthrough::MakerLine.taken_in?(playthrough)

    Playthrough::MakerLine.seat!(playthrough, move, request_token.presence || SecureRandom.uuid)
  end

  # LETTING THE GAME ACT, in a game the player narrates: a submission like a
  # typed line's, accepted in order and paid for the same way, whose line is
  # the engine's (`Playthrough::RustEngine::ACT_LINE`). A front end plays it
  # with `#play` exactly as it plays a typed line; the engine picks the act.
  # Answers nil, having written nothing, in a game told any other way.
  def act!(request_token = nil)
    return nil unless playthrough.player_narrates?

    accept!(Playthrough::RustEngine::ACT_LINE, request_token)
  end

  # THE TURN WAITING FOR THE PLAYER'S PARAGRAPH, as a `Scene`, or nil: the
  # latest turn the game chose, until a paragraph is written for it. Reads only.
  def waiting
    return nil unless playthrough.player_narrates?

    id = glance.waiting
    playthrough.story.scenes.find_by(id: id) if id
  end

  # THE FACTS CARD for a scene a turn the game chose was answered with, or nil
  # for any other scene; see `FactsCard`. Reads only.
  def facts_card(scene)
    return nil unless playthrough.player_narrates?

    document = Playthrough::RustEngine.facts_card(playthrough, scene)
    FactsCard.from(document) if document
  end

  # HERE IS MY PARAGRAPH, for a scene the game chose: kept beside the scene by
  # the engine, which refuses any other scene (`not_chosen`) and any game told
  # another way (`wrong_mode`), then checked against the turn's facts by
  # `Story::Audit`'s own checks and the finding kept on the row as a note. The
  # check never refuses anything; the paragraph is kept as written. A second
  # paragraph for the scene replaces the first and is checked again. Answers
  # the `Playthrough::Paragraph`, or nil for nothing written.
  #
  # The engine keeps beside it the request a narrator would have been sent for
  # the turn, and the consent this picks: the owner's in a game no invited
  # player plays, nothing in any other (`Playthrough::Paragraph.consent_for`).
  # A verdict already on the turn judged other words -- the engine's, or a
  # paragraph since rewritten -- so it is cleared when the words change.
  def write_paragraph!(scene, text)
    text = text.to_s.strip
    return nil if text.empty?

    before = playthrough.paragraphs.for_scenes.find_by(scene: scene)&.text
    id = Playthrough::RustEngine.write_paragraph(playthrough, scene, text,
                                                 consent: Playthrough::Paragraph.consent_for(playthrough))
    paragraph = Playthrough::Paragraph.find(id)
    playthrough.feedbacks.where(scene: scene).destroy_all unless before == text
    check_paragraph!(paragraph, scene)
  end

  # WRITING MODE: WHAT THE OWNER DID WITH A MODEL'S DRAFT of a paragraph of
  # this game -- `kept`, `edited` or `rewritten` (`Playthrough::Paragraph::
  # REVISIONS`) -- kept beside the scene by the engine, which copies the draft
  # for a keep and refuses a game an invited player plays (`invited`), a scene
  # holding no model's draft of this game (`no_draft`) and an edit or rewrite
  # with no words (`no_words`). Then checked against the turn's records by
  # `Story::Audit`'s own checks, exactly as `#write_paragraph!` checks a
  # paragraph, and the finding kept on the row as a note: a note, never a gate.
  # A second revision replaces the first and is checked again. Answers the
  # `Playthrough::Paragraph`.
  #
  # The scene keeps the draft, and a verdict on the turn judged the draft, so
  # it stands: the verdicts measure models and these controls author the
  # story. Nothing a model is later handed reads the owner's words.
  def revise_paragraph!(scene, revision, text = nil)
    words = text.to_s.strip
    id = Playthrough::RustEngine.revise_paragraph(playthrough, scene, revision, words,
                                                  consent: Playthrough::Paragraph.consent_for(playthrough))
    check_paragraph!(Playthrough::Paragraph.find(id), scene)
  end

  # WRITING MODE: WHAT THE OWNER DID WITH WHAT ONE PERSON SAID on a
  # conversation turn of this game -- the person's own answer
  # (`interactions.action`), kept, edited or rewritten as a line of its own
  # beside the scene's paragraph. The engine writes the row
  # (`Engine::revise_line`) and refuses what `#revise_paragraph!` refuses,
  # with `no_draft` for a scene where `character` gave no answer a model wrote
  # in this game. Then checked exactly as a paragraph is: `Story::Audit.paragraph`
  # reads the line in the scene's place, unchanged, and its flags are kept as a
  # note, never a gate. A line makes fewer claims than a paragraph, so it trips
  # fewer checks, and the checks for something missing compare records with
  # the receipt and never read the words. Answers the `Playthrough::Paragraph`.
  #
  # The person's answer stays as the model wrote it, and that is what the
  # person and the narrator are later handed.
  def revise_line!(scene, character, revision, text = nil)
    words = text.to_s.strip
    id = Playthrough::RustEngine.revise_line(playthrough, scene, character, revision, words,
                                             consent: Playthrough::Paragraph.consent_for(playthrough))
    check_paragraph!(Playthrough::Paragraph.find(id), scene)
  end

  # Plays a line through the one loop. `on_start` receives the line as the turn
  # begins; `on_finish` receives an `Ending` exactly once, when the turn ended
  # either way -- including when it raised, in which case the error still
  # propagates afterwards. The block receives prose chunks (a preview; see the
  # header). `on_error` receives a raised error after it has been told, for a
  # front end that has to know the turn's own ending was already delivered.
  # Returns the turn's outcome.
  #
  # THE RUST ENGINE PLAYS IT, the whole turn, through its extension; see
  # `Playthrough::RustEngine`. A line with no request token is given one, since
  # the engine keeps every line in the submission queue. The Ruby loop plays
  # only where `Playthrough::RustEngine.engine` says it is wanted -- a block
  # that asked for it by name -- and never for a player.
  def play(line, request_token: nil, on_start: nil, on_finish: nil, on_error: nil, &block)
    failure = lambda do |error|
      told = self.class.ending_for(error, playthrough_id: playthrough.id)
      on_finish&.call(told) if told
      on_error&.call(error)
    end
    turn = if Playthrough::RustEngine.engine == :rust
      request_token ||= SecureRandom.uuid
      Playthrough::RustEngine::Turn.new(playthrough)
    else
      Playthrough::Turn.new(playthrough)
    end
    finish = lambda do |outcome|
      command = playthrough.commands.find_by(request_token: request_token, command: line) if request_token
      on_finish&.call(ending(outcome, turn, command))
    end
    # Every call this turn makes is spent on the game's player; see `Current`.
    Current.set(player: playthrough.player, playthrough: playthrough) do
      turn.play(line, request_token: request_token, on_start: on_start,
                on_finish: finish, on_error: failure, &block)
    end
  end

  # THE ROUND A TURN FOUGHT, when it fought one and the fight is still on; see
  # `Round`. The turn's own round is the one its journal saved, so a finish
  # read after a later round still reports its own; a turn with no submission
  # (the Ruby loop's untokened lines) reads the newest round there is. Nil when
  # the round has no blows, which is every turn that is not a fight's. Reads
  # only, on a fresh hold: it is asked mid-turn, when the one the turn is
  # playing must not be reloaded under it.
  def round_fought(command = nil)
    battle = Playthrough::Battle.new(Playthrough.find(playthrough.id))
    number = command&.journal&.dig("steps", "round")
    number = battle.last_round unless number.is_a?(Integer)
    blows = battle.exchange(number)
    Round.new(blows: blows, sentence: battle.lead(blows)) if blows.any?
  end

  # WHERE THE GAME STANDS NOW; see `Standing`. Reads only.
  def standing
    playthrough.reload
    saved = Playthrough::Command.resume_target(playthrough)
    running = playthrough.commands.where(status: %w[pending running]).order(:id).first
    action =
      if saved.nil? then nil
      elsif saved.status == "running" && !saved.recoverable?
        saved.journal.blank? ? :acknowledge : :none
      else :resume
      end
    ended = Playthrough::EndNotice.for(playthrough) if playthrough.over?
    Standing.new(over: playthrough.over?,
                 ended: ended&.sentence, finished: ended&.finished,
                 busy: !running.nil?, running_turn: running,
                 saved_turn: saved, saved_action: action)
  end

  # LETTING GO OF AN OLD INTERRUPTED TURN, which is the one thing a player may
  # do to a turn that cannot be resumed. Pre-journal workers left no evidence
  # from which to replay safely, so only an explicit acknowledgement closes
  # one, retaining every saved effect. Taking the game's lock waits for any
  # still-live worker; it cannot discard a recoverable command or a completed
  # turn. Raises RecordNotFound for a command of another game.
  def acknowledge_interruption!(command_id)
    GameLock.synchronize("playthrough", playthrough.id) do
      submission = playthrough.commands.find(command_id)
      if submission.status == "running" && submission.journal.blank?
        submission.update!(status: "failed", error_kind: "interruption_acknowledged")
      end
      submission
    end
  end

  # "NOT YET", to the ending the story offers once every goal is met
  # (`Glance#ending_offer`): the offer is withdrawn and `/end` still ends the
  # story on the outcome already fixed. Any typed line is "Not yet" too, by the
  # engine's own rule, so this is only the button. Writes nothing while no
  # ending is offered. Taken under the game's lock, so it waits for a turn
  # still in hand.
  def put_off_ending!
    GameLock.synchronize("playthrough", playthrough.id) do
      Playthrough::RustEngine.put_off_ending(playthrough)
    end
  end

  # PUTTING THE GAME BACK AT ONE OF ITS CHECKPOINTS, by id: the game's rows made
  # what they were at that arrival, and every turn since left standing as a
  # dead branch (`Playthrough::Checkpoint::Restore`, which takes the game's
  # lock). Answers the game, reloaded. Raises
  # `Playthrough::Checkpoint::Restore::Refused` having written nothing, and
  # RecordNotFound for a checkpoint that does not exist.
  def restore!(checkpoint_id)
    Playthrough::Checkpoint::Restore.restore!(playthrough, Playthrough::Checkpoint.find(checkpoint_id))
  end

  # A PRESS ON ONE OF THE MAKER'S ANSWERS, by the line's id: kept on the line
  # and posted to the letterbox (`Playthrough::MakerLine#press!`). A press that
  # goes back -- "From here", "From the door" on a `done` -- puts the game back
  # at its checkpoint first (`#restore!`), and is kept only once it is back.
  # Raises `Playthrough::MakerLine::Refused` or
  # `Playthrough::Checkpoint::Restore::Refused`, having written nothing.
  def press!(maker_line_id, button)
    maker_line = playthrough.maker_lines.find(maker_line_id)
    maker_line.press!(button) { |checkpoint| restore!(checkpoint.id) }
  end

  # THE TURNS THIS GAME CAN BE PUT BACK TO, newest first: its live
  # checkpoints, each with its room and its scene (for what was typed), and
  # without the payload a list never reads (`Playthrough::Checkpoint::LISTED`).
  # Reads only.
  def checkpoints
    playthrough.checkpoints.live.select(*Playthrough::Checkpoint::LISTED).includes(:location, :scene).order(id: :desc)
  end

  # THE LINE A WORKER IS TELLING RIGHT NOW, or nil: the oldest submission not
  # yet finished, while somebody holds the game's lock. A page loaded in the
  # middle of a turn draws it as the turn in flight, as the job's own start
  # does, rather than an idle box beside "Your command is saved but has not
  # finished" -- which is what a saved turn NOBODY is telling looks like, and
  # what this is not. The prose already told is not drawn again; what is still
  # to come streams in, and the turn's end replaces the page. Reads only.
  def in_flight
    return unless GameLock.held?("playthrough", playthrough.id)

    playthrough.commands.where(status: %w[pending running]).order(:id).first
  end

  # WHAT THE LAST TURN LEFT THE PLAYER TOLD, rebuilt from its submission row so
  # a reload says what the broadcast said: the refusal, the crisis notice, the
  # setup or failure copy. Only the newest finished submission speaks, and only
  # while nothing is queued behind it -- a later line is its own answer. The
  # engine's own words for a turn it could not play are not stored, so a failed
  # row reads as the app's failure copy. Reads only.
  def last_ending
    latest = playthrough.commands.order(:id).last
    return Ending.plain if latest.nil? || latest.status.in?(%w[pending running])

    case latest.status
    when "failed"
      case latest.error_kind
      when "crisis" then Ending.new(error: nil, safety_notice: true, refusal: nil)
      when "error" then Ending.new(error: Playthrough::TurnFailureNotice::MESSAGE, safety_notice: false, refusal: nil)
      else Ending.plain
      end
    else
      outcome = latest.outcome
      Ending.new(
        error: (Playthrough::SetupNotice.for(outcome.rendering_error) if outcome.is_a?(Scene)) || unexplained(outcome, latest),
        safety_notice: outcome.is_a?(Scene) && outcome.safety_notice.present?,
        refusal: (outcome if outcome.is_a?(Playthrough::Refusal))
      )
    end
  end

  # WHAT THE SIDE PANELS SHOW NOW, and which verbs are open from here: a fresh
  # read of the records every call, by the engine that plays the turns, so a
  # front end asks again after a turn. Reads only; see `Playthrough::Glance`.
  def glance = Playthrough::Glance.new(playthrough)

  private

  # What `Story::Audit`'s checks find in a paragraph's words read in the
  # scene's place, kept on the row as notes, and the row answered. The engine
  # clears `audit` whenever it writes the words and cannot run these checks,
  # so this side always does.
  def check_paragraph!(paragraph, scene)
    flags = Story::Audit.paragraph(scene, paragraph.text)
    paragraph.update!(audit: { "flags" => flags.map { |flag| { "code" => flag.code.to_s, "headline" => flag.headline,
                                                               "evidence" => flag.evidence_line } } })
    paragraph
  end

  # A committed turn whose prose fell back to the engine's own words because the
  # app has no narrator to ask. The turn is finished and its effects stand, so
  # this is not a `TurnFailureNotice` -- but it must not read as a working game
  # either. `Scene#rendering_error` is the receipt the fallback left behind.
  def ending(outcome, turn, command)
    Ending.new(
      error: (Playthrough::SetupNotice.for(outcome.rendering_error) if outcome.is_a?(Scene)) || unexplained(outcome, command),
      safety_notice: turn.safety_notice,
      refusal: (outcome if outcome.is_a?(Playthrough::Refusal))
    )
  end

  # A TURN THAT ENDED WITH NOTHING TO SHOW IS NEVER SILENT. A finished turn
  # answers a Scene, a refusal, or -- a round of a fight that did not end it --
  # the blows of `#round_fought`, which the panel and the protocol report. Any
  # other empty answer is a turn the player would otherwise read as nothing at
  # all, so it gets the app's failure copy and the maintainer gets a log line.
  def unexplained(outcome, command)
    return nil if outcome.is_a?(Scene) || outcome.is_a?(Playthrough::Refusal) || round_fought(command)

    Rails.logger.warn { "Turn finished with nothing to show: playthrough #{playthrough.id}, submission #{command&.id.inspect}" }
    Playthrough::TurnFailureNotice::MESSAGE
  end

  # `game:new` generates the opening location and realizes it, so it is the
  # story's first realized location. Stubs are skipped: they are exits nobody
  # has walked into yet, with a name and a teaser but nothing to read.
  #
  # Returns nil for a story generated before opening locations existed. There
  # is nothing honest to start such a story at -- inventing a room would put
  # the player somewhere the story does not contain -- so `begin!` refuses with
  # an explanation instead.
  # A GAME THE PLAYER NARRATES IS STARTED BY THE ENGINE (`RustEngine.start`),
  # because walking into the opening room is the first thing such a game
  # notices of it -- the people, the ways out, every fixed piece and a rolled
  # few loose things (the engine's `noticed.rs`) -- and that tier is the
  # engine's and runs at its start and nowhere else. A game this side created
  # would open having noticed nothing, and the room would wait for a look to
  # show even its furniture.
  #
  # The engine picks the room and the scene by the rules `.opening_location`
  # and `.opening_scene` follow and copies the party and the room as
  # `Playthrough#take_up_the_opening_snapshot` does, so the game is the one
  # `Playthrough.create!` would have made; what is this side's is set after:
  # the player it belongs to, a token from `has_secure_token` (the engine's
  # own is not drawn from a secure source, and this is what binds a browser
  # session to a game), and the scene where the story has no opening one.
  def self.started_by_the_engine(story, player:, location:, scene:, mode:)
    playthrough = Playthrough.find(Playthrough::RustEngine.start(story, mode))
    unless playthrough.current_location == location
      raise Playthrough::RustEngine::EngineError.new(:unsupported, "the engine opened the game in " \
                                                                   "#{playthrough.current_location&.name.inspect}, " \
                                                                   "not #{location.name.inspect}")
    end

    playthrough.regenerate_token
    playthrough.update!(player: player, current_scene: playthrough.current_scene || scene)
    playthrough
  end
  private_class_method :started_by_the_engine

  def self.opening_location(story)
    story.locations.realized.order(:id).first
  end

  # The first entry in the turn log, and the reason a playthrough does not start
  # with an empty one.
  #
  # A world carries its own opening arrival: `rake game:new` narrates it once
  # with `Scene::Generator.opening`, the exporter writes it into the seed file
  # where it is hand-authored, and the loader loads it. So the normal answer
  # here is to hand the playthrough that Scene -- no model call on the one
  # screen a new player sees first, and real narrated prose rather than a room
  # description standing in for an arrival nobody wrote.
  #
  # Every playthrough of a story starts on the SAME opening Scene, which is what
  # makes it world rather than progress. The turn log walks backwards from
  # `current_scene`, so two playthroughs branching off one opening still each
  # read their own turns; `Scene#next_scenes` is plural for the forward
  # direction that stopped being single-valued.
  #
  # The fallback covers a story built before opening arrivals existed, and the
  # in-memory stories tests build: the room's own description, as #73 wrote it.
  # That scene is per-playthrough progress, so it is NOT marked `is_opening`.
  def self.opening_scene(story, location)
    story.opening_scene || Scene.create!(
      story: story,
      location: location,
      description: location.description,
      summary: "The story opens in #{location.name}.",
      story_timestamp: story.start_time
    )
  end

  def self.no_opening_location_message(story)
    "#{story.title} has no realized opening location -- either it predates " \
      "`rake game:new` generating them, or its opening room is still a stub. " \
      "Generate a new story to play."
  end

  # THE DOCTOR'S REMEDY, IN THE OPERATOR'S OWN TERMINAL. It is the same advice
  # `Story::Doctor`'s `:no_protagonist` finding gives and it is split the same
  # way, because telling somebody to mark a character that does not exist is
  # worse than useless: a `rake game:new` world has no characters at all and
  # needs one made first, while a world that has people needs one of them
  # promoted.
  def self.no_protagonist_message(story)
    remedy =
      if story.characters.none?
        "It has no characters at all -- make one with " \
          "`rails runner \"Story.find(#{story.id}).create_character\"`, then mark them the player with " \
          "`rails runner \"Story.find(#{story.id}).characters.first.update!(is_protagonist: true)\"`."
      else
        "Mark one of its characters the player with " \
          "`rails runner \"Story.find(#{story.id}).characters.first.update!(is_protagonist: true)\"`."
      end

    "#{story.title} has no player character yet, so there would be nobody to play: " \
      "nothing could be picked up or carried in it. #{remedy}"
  end
  private_class_method :opening_location, :opening_scene, :no_opening_location_message,
                       :no_protagonist_message
end
