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

  test "every kind's factory row is a valid answer" do
    Playthrough::MakerLine::KINDS.each do |kind|
      assert_predicate build(:playthrough_maker_line, kind.to_sym), :valid?, kind
    end
  end

  test "a channel nothing writes yet is not one" do
    assert_not_predicate build(:playthrough_maker_line, channel: "chat"), :valid?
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

    assert_includes error.record.errors[:reply_kind], "is not included in the list"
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
    assert_equal %w[undo carry_on], build(:playthrough_maker_line, :done).buttons
    assert_equal %w[keep_old take_new both], build(:playthrough_maker_line, :clash).buttons
    %i[noted queued cannot].each { |kind| assert_empty build(:playthrough_maker_line, kind).buttons, kind }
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

  test "the page is told by the line's own element, never by the whole log" do
    line = create(:playthrough_maker_line)

    assert_turbo_stream_broadcasts(line.playthrough, count: 1) { line.broadcast_drawn! }
    drawn = capture_turbo_stream_broadcasts(line.playthrough) { line.broadcast_drawn! }.sole
    assert_equal "append", drawn["action"]
    assert_equal Playthrough::MakerLine::LOG, drawn["target"]

    line.answer!(kind: "cannot", words: "that is this game's, not the world's.")
    redrawn = capture_turbo_stream_broadcasts(line.playthrough) { line.broadcast_redrawn! }.sole
    assert_equal "replace", redrawn["action"]
    assert_equal ActionView::RecordIdentifier.dom_id(line), redrawn["target"]
    assert_includes redrawn.to_html, "I cannot do that from here:"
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
