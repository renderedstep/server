require "test_helper"
require "turbo/broadcastable/test_helper"

# A line to the Maker: kept, answered once out of a closed set of kinds, and
# pressed once out of the buttons that kind offers. Where it is caught is the
# session's (`Playthrough::SessionTest`), where it is posted the letterbox's
# (`Playthrough::MakerLine::LetterboxTest`).
class Playthrough::MakerLineTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper

  test "a line is valid with a game, a token and some words, and waits" do
    line = build(:playthrough_maker_line)

    assert_predicate line, :valid?
    assert_predicate line, :pending?
    assert_equal "direction", line.channel
    assert_empty line.buttons
  end

  test "every kind's factory row is a valid answer, and each door's row is valid" do
    Playthrough::MakerLine::KINDS.each do |kind|
      assert_predicate build(:playthrough_maker_line, kind.to_sym), :valid?, kind
    end
    assert_predicate build(:playthrough_maker_line, :chat), :valid?
    assert_predicate build(:playthrough_maker_line, :session), :valid?
  end

  test "a channel that is not a door is not one" do
    assert_not_predicate build(:playthrough_maker_line, channel: "email"), :valid?
  end

  test "each door is answered only out of its own kinds" do
    assert_not_predicate build(:playthrough_maker_line, :talk, channel: "direction", reply_proposal: nil), :valid?
    assert_not_predicate build(:playthrough_maker_line, :noted, channel: "chat"), :valid?

    line = create(:playthrough_maker_line, :chat)
    error = assert_raises(ActiveRecord::RecordInvalid) { line.answer!(kind: "done", words: "A window.", quote: "A window.") }
    assert_match(/talk/, error.record.errors[:reply_kind].sole)
    assert_predicate line.reload, :pending?
  end

  test "only a talk may propose" do
    assert_not_predicate build(:playthrough_maker_line, :noted, reply_proposal: "There is a window."), :valid?
    line = create(:playthrough_maker_line)
    assert_raises(ActiveRecord::RecordInvalid) { line.answer!(kind: "noted", words: "kept.", proposal: "A window.") }
  end

  test "a session line is a move of the switch, posted, and nothing answers it" do
    assert_not_predicate build(:playthrough_maker_line, :session, text: "lie down"), :valid?
    assert_not_predicate build(:playthrough_maker_line, :session, status: "pending"), :valid?
    assert_not_predicate build(:playthrough_maker_line, status: "posted"), :valid?

    line = create(:playthrough_maker_line, :session)
    assert_raises(Playthrough::MakerLine::Refused) { line.answer!(kind: "talk", words: "Sit.") }
    assert_equal Playthrough::MakerLine::SEATS.dig("sit_down", :notice), line.notice
  end

  test "accept keeps the words after the marker and the scene the player stood in" do
    game = create(:playthrough, :in_scene)

    line = Playthrough::MakerLine.accept!(game, "//   there should be a window  ", "t-1")

    assert_predicate line, :persisted?
    assert_equal "there should be a window", line.text
    assert_equal game.current_scene, line.scene
    assert_equal "pending", line.status
  end

  test "accept takes a resend of one submit as one line, and a second submit as a second" do
    game = create(:playthrough, :in_scene)

    first = Playthrough::MakerLine.accept!(game, "// a window", "t-1")
    resent = Playthrough::MakerLine.accept!(game, "// a window", "t-1")
    again = Playthrough::MakerLine.accept!(game, "// a window", "t-2")

    assert_equal first, resent
    assert_not_predicate resent, :previously_new_record?
    assert_not_equal first, again
    assert_equal 2, game.maker_lines.count
  end

  test "a marker with nothing after it says nothing" do
    game = create(:playthrough, :in_scene)

    assert_nil Playthrough::MakerLine.accept!(game, "//   ", "t-1")
    assert_equal 0, game.maker_lines.count
  end

  test "only a game nobody was invited to takes directions" do
    assert Playthrough::MakerLine.taken_in?(build(:playthrough))
    assert_not Playthrough::MakerLine.taken_in?(build(:playthrough, player: build(:player)))
  end

  test "the pane is drawn only where a game takes lines and a letterbox is named" do
    had, previous = ENV.key?("MAKER_LETTERBOX_DIR"), ENV["MAKER_LETTERBOX_DIR"]
    owners, invited = build(:playthrough), build(:playthrough, player: build(:player))

    ENV["MAKER_LETTERBOX_DIR"] = Dir.tmpdir
    assert Playthrough::MakerLine.paned?(owners)
    assert_not Playthrough::MakerLine.paned?(invited)

    ENV.delete("MAKER_LETTERBOX_DIR")
    assert_not Playthrough::MakerLine.paned?(owners)
  ensure
    had ? ENV["MAKER_LETTERBOX_DIR"] = previous : ENV.delete("MAKER_LETTERBOX_DIR")
  end

  test "say keeps what the pane sent with a message on the line it writes, and a resend changes none of it" do
    game = create(:playthrough, :in_scene)
    context = { "screen" => "375x667", "visual_viewport" => "375x346" }

    chat = Playthrough::MakerLine.say!(game, "the box hides", "t-1", context: context)
    direction = Playthrough::MakerLine.say!(game, "// a window", "t-2", context: context)
    assert_equal [ context, context ], [ chat.reload.context, direction.reload.context ]

    assert_equal chat, Playthrough::MakerLine.say!(game, "the box hides", "t-1", context: { "screen" => "1x1" })
    assert_equal context, chat.reload.context
    assert_nil Playthrough::MakerLine.accept!(game, "// from the bar", "t-3").context
  end

  test "an answer is written once, out of the closed kinds" do
    line = create(:playthrough_maker_line)

    line.answer!(kind: "noted", words: "  the cook remembers the flood.  ")

    assert_predicate line.reload, :answered?
    assert_equal "noted", line.reply_kind
    assert_equal "the cook remembers the flood.", line.reply_words
    assert_not_nil line.answered_at
    assert_raises(Playthrough::MakerLine::Refused) { line.answer!(kind: "cannot", words: "no") }
    assert_equal "noted", line.reload.reply_kind
  end

  test "an answer of a kind outside the list is refused and nothing is written" do
    line = create(:playthrough_maker_line)

    error = assert_raises(ActiveRecord::RecordInvalid) { line.answer!(kind: "maybe", words: "perhaps") }

    assert_equal [ "is not one a direction line is answered with (done, noted, queued, clash, cannot)" ],
                 error.record.errors[:reply_kind]
    assert_predicate line, :pending?
    assert_predicate line.reload, :pending?
    assert_nil line.reply_kind
  end

  test "an answer with no words, or a done or clash with nothing to quote, is refused" do
    line = create(:playthrough_maker_line)

    assert_raises(ActiveRecord::RecordInvalid) { line.answer!(kind: "noted", words: "  ") }
    assert_raises(ActiveRecord::RecordInvalid) { line.answer!(kind: "done", words: "A window.") }
    assert_raises(ActiveRecord::RecordInvalid) { line.answer!(kind: "clash", words: "No.", quote: " ") }
    assert_predicate line.reload, :pending?

    line.answer!(kind: "done", words: "A window.", quote: "A narrow window over the stove.")
    assert_equal "A narrow window over the stove.", line.reload.reply_quote
  end

  test "each kind offers its own buttons, and only those" do
    assert_equal %w[undo carry_on from_the_door from_here], build(:playthrough_maker_line, :done).buttons
    assert_equal %w[keep_old take_new both], build(:playthrough_maker_line, :clash).buttons
    %i[noted queued cannot].each { |kind| assert_empty build(:playthrough_maker_line, kind).buttons, kind }
  end

  # The two ways back are offered only once there is a checkpoint to go back
  # to: "From here" the turn just before the line was said, "From the door"
  # the turn just before the room it was said in was walked into. The opening
  # room was never walked into, so it has no door.
  test "a done answer offers each way back only with a checkpoint behind it" do
    game = create(:playthrough, :in_scene)
    opening = Playthrough::Checkpoint.take!(game, arrival: true)
    early = create(:playthrough_maker_line, :done, playthrough: game)
    assert_equal %w[undo carry_on from_here], early.offered
    assert_equal opening, early.checkpoint_for("from_here")
    assert_nil early.checkpoint_for("from_the_door")
    assert_nil early.checkpoint_for("undo")
    assert_raises(Playthrough::MakerLine::Refused) { early.press!("from_the_door") }

    door = Playthrough::Checkpoint.take!(game, arrival: false)
    Playthrough::Checkpoint.take!(game, arrival: true)
    here = Playthrough::Checkpoint.take!(game, arrival: false)
    late = create(:playthrough_maker_line, :done, playthrough: game)
    assert_equal %w[undo carry_on from_the_door from_here], late.offered
    assert_equal [ here, door ], %w[from_here from_the_door].map { |button| late.checkpoint_for(button) }
  end

  test "a press is kept as a record, once, and only out of the kind's buttons" do
    line = create(:playthrough_maker_line, :clash)

    assert_raises(Playthrough::MakerLine::Refused) { line.press!("undo") }
    assert_raises(Playthrough::MakerLine::Refused) { line.press!("keep old") }
    assert_nil line.reload.press

    line.press!("take_new")

    assert_equal "take_new", line.reload.press
    assert_not_nil line.pressed_at
    assert_empty line.offered
    assert_raises(Playthrough::MakerLine::Refused) { line.press!("both") }
    assert_equal "take_new", line.reload.press
  end

  test "a line nobody has answered takes no press" do
    line = create(:playthrough_maker_line)

    assert_raises(Playthrough::MakerLine::Refused) { line.press!("undo") }
  end

  test "a press the kind does not offer cannot be saved around the method either" do
    line = build(:playthrough_maker_line, :noted, press: "undo")

    assert_not_predicate line, :valid?
    assert_predicate line.errors[:press], :any?
  end

  test "the page is told by the line's own elements, in the log and the thread, never the whole of either" do
    line = create(:playthrough_maker_line)

    drawn = capture_turbo_stream_broadcasts(line.playthrough) { line.broadcast_drawn! }
    assert_equal [ %w[append log_entries], %w[append maker_thread] ], drawn.map { |s| [ s["action"], s["target"] ] }
    assert_includes drawn.first.to_html, %(id="#{line.dom_id_in(:log)}")
    assert_includes drawn.second.to_html, %(id="#{line.dom_id_in(:thread)}")

    line.answer!(kind: "cannot", words: "that is this game's, not the world's.")
    redrawn = capture_turbo_stream_broadcasts(line.playthrough) { line.broadcast_redrawn! }
    assert_equal [ [ "replace", ActionView::RecordIdentifier.dom_id(line) ], [ "replace", "thread_#{ActionView::RecordIdentifier.dom_id(line)}" ] ],
                 redrawn.map { |s| [ s["action"], s["target"] ] }
    redrawn.each { |stream| assert_includes stream.to_html, "I cannot do that from here:" }
  end

  test "a chat line is drawn in the thread only; a session line redraws the switch as well" do
    chat = create(:playthrough_maker_line, :chat)
    assert_equal [ "maker_thread" ], capture_turbo_stream_broadcasts(chat.playthrough) { chat.broadcast_drawn! }.map { |s| s["target"] }

    seat = create(:playthrough_maker_line, :session)
    assert_equal %w[maker_thread maker_seat],
                 capture_turbo_stream_broadcasts(seat.playthrough) { seat.broadcast_drawn! }.map { |s| s["target"] }
  end

  # THE CHAT PANEL'S DOOR.

  test "say keeps a message as a chat line, and one beginning // as a direction" do
    game = create(:playthrough, :in_scene)

    chat = Playthrough::MakerLine.say!(game, "  what if it rained?  ", "t-1")
    direction = Playthrough::MakerLine.say!(game, "// it rains", "t-1")

    assert_equal [ "chat", "what if it rained?", game.current_scene ], [ chat.channel, chat.text, chat.scene ]
    assert_equal [ "direction", "it rains" ], [ direction.channel, direction.text ]
    assert_nil Playthrough::MakerLine.say!(game, "   ", "t-2")
    assert_nil Playthrough::MakerLine.say!(game, "//", "t-2")
    assert_equal Playthrough::MakerLine.say!(game, "what if it rained?", "t-1"), chat
  end

  test "a talk offers Make it so and Not yet only when it proposed something" do
    assert_equal %w[make_it_so not_yet], build(:playthrough_maker_line, :talk).buttons
    assert_empty build(:playthrough_maker_line, :talk, reply_proposal: nil).buttons
    assert_empty build(:playthrough_maker_line, :talk, reply_proposal: "  ").buttons
  end

  test "Make it so submits the proposal as a direction pointing back at the talk, once" do
    talk = create(:playthrough_maker_line, :talk)

    talk.press!("make_it_so")

    made = talk.made
    assert_predicate made, :persisted?
    assert_equal [ "direction", "pending", "There is a narrow window over the stove.", talk ],
                 [ made.channel, made.status, made.text, made.proposed_in ]
    assert_equal talk.playthrough.current_scene, made.scene
    assert_raises(Playthrough::MakerLine::Refused) { talk.press!("not_yet") }
    assert_equal 2, talk.playthrough.maker_lines.count
  end

  test "Not yet records itself and makes nothing" do
    talk = create(:playthrough_maker_line, :talk)

    talk.press!("not_yet")

    assert_nil talk.made
    assert_equal 1, talk.playthrough.maker_lines.count
    assert_not_predicate talk, :awaiting_press_reply?
  end

  test "a press that asks for something waits for the Maker's acknowledgement, which is written once" do
    line = create(:playthrough_maker_line, :done)
    assert_raises(Playthrough::MakerLine::Refused) { line.acknowledge_press!("Undone.") }

    line.press!("undo")
    assert_predicate line, :awaiting_press_reply?
    assert_raises(Playthrough::MakerLine::Refused) { line.acknowledge_press!("  ") }

    line.acknowledge_press!("  Undone: the kitchen has no window again. ")

    assert_equal "Undone: the kitchen has no window again.", line.reload.press_reply
    assert_not_nil line.press_replied_at
    assert_not_predicate line, :awaiting_press_reply?
    assert_raises(Playthrough::MakerLine::Refused) { line.acknowledge_press!("Again.") }
  end

  test "only undo, take new and both wait to be acknowledged" do
    assert_equal %w[undo take_new both], Playthrough::MakerLine::ASKING
    assert_not_predicate build(:playthrough_maker_line, :done, press: "carry_on"), :awaiting_press_reply?
    assert_not_predicate build(:playthrough_maker_line, :clash, press: "keep_old"), :awaiting_press_reply?
    assert_predicate build(:playthrough_maker_line, :clash, press: "both"), :awaiting_press_reply?
  end

  test "an acknowledgement with no press cannot be saved around the method" do
    assert_not_predicate build(:playthrough_maker_line, :done, press_reply: "Undone."), :valid?
  end

  test "the switch sits down and stands up in turn, and a move it is already in writes nothing" do
    game = create(:playthrough, :in_scene)
    assert_not Playthrough::MakerLine.seated?(game)
    assert_equal "sit_down", Playthrough::MakerLine.next_seat(game)
    assert_nil Playthrough::MakerLine.seat!(game, "stand_up", "t-1")
    assert_nil Playthrough::MakerLine.seat!(game, "lie_down", "t-1")

    sat = Playthrough::MakerLine.seat!(game, "sit_down", "t-1")
    assert_equal [ "session", "posted", "sit_down" ], [ sat.channel, sat.status, sat.text ]
    assert Playthrough::MakerLine.seated?(game)
    assert_nil Playthrough::MakerLine.seat!(game, "sit_down", "t-2")

    Playthrough::MakerLine.seat!(game, "stand_up", "t-3")
    assert_not Playthrough::MakerLine.seated?(game)
    assert_equal %w[sit_down stand_up], game.maker_lines.seats.order(:id).pluck(:text)
  end

  test "how long ago is said in minutes, then hours and minutes" do
    now = Time.zone.parse("2026-12-13 12:00:00")

    assert_equal "just now", Playthrough::MakerLine.since(now - 59, now)
    assert_equal "1 min ago", Playthrough::MakerLine.since(now - 60, now)
    assert_equal "59 min ago", Playthrough::MakerLine.since(now - 3599, now)
    assert_equal "1 h 5 min ago", Playthrough::MakerLine.since(now - 3900, now)
  end

  # A foreign key into `playthroughs` or `scenes` changes those tables' shape
  # as the engine reads it, and it then refuses to open the database at all;
  # see the migration. The association is what keeps the rows with the game.
  test "the table has no foreign key, so the engine opens a database that holds it" do
    assert_empty ActiveRecord::Base.connection.foreign_keys(Playthrough::MakerLine.table_name)
  end

  test "the owner's lines to the Maker are never packaged and never in a request's rows" do
    table = Playthrough::MakerLine.table_name

    assert_includes Playthrough::SqlitePackage::NEVER_PACKAGED, table
    assert_includes Playthrough::Requests::SKIPPED, table
    assert_includes EngineVectors::Records::SKIPPED, table
    create(:playthrough_maker_line)
    assert_not_includes Playthrough::Requests.dump.keys, table
  end

  test "lines go with their game" do
    line = create(:playthrough_maker_line)

    line.playthrough.destroy!

    assert_not Playthrough::MakerLine.exists?(line.id)
  end
end
