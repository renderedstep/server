require "test_helper"

# The letterbox: one whole JSON file per line and per press when
# `MAKER_LETTERBOX_DIR` names a directory, nothing at all when it does not, and
# an answer read back with its shape checked.
class Playthrough::MakerLine::LetterboxTest < ActiveSupport::TestCase
  Letterbox = Playthrough::MakerLine::Letterbox

  setup do
    @dir = Pathname.new(Dir.mktmpdir("letterbox"))
    room = create(:location, name: "the kitchen")
    @game = create(:playthrough, story: room.story, current_location: room,
                                 current_scene: create(:scene, story: room.story, location: room))
  end

  teardown { FileUtils.remove_entry(@dir) }

  test "unset, a line is still kept and no file is written anywhere" do
    with_letterbox(nil) do
      line = Playthrough::MakerLine.accept!(@game, "// a window", "t-1")

      assert_predicate line, :persisted?
      assert_nil Letterbox.directory
      assert_nil Letterbox.post(line)
    end
    assert_empty @dir.children
  end

  test "a new line is posted whole: the words, the door, the story, the room, the scene, the ids and the code" do
    line = with_letterbox(@dir) { Playthrough::MakerLine.accept!(@game, "//  a window over the stove", "t-1") }

    assert_equal [ "maker-line-#{line.id}.json" ], @dir.children.map { |path| path.basename.to_s }
    posted = JSON.parse(@dir.join("maker-line-#{line.id}.json").read)
    assert_equal "line", posted["event"]
    assert_equal line.id, posted["maker_line"]
    assert_equal @game.id, posted["playthrough"]
    assert_equal "direction", posted["channel"]
    assert_equal "a window over the stove", posted["line"]
    assert_equal @game.story.title, posted["story"]
    assert_equal "the kitchen", posted["room"]
    assert_equal @game.current_scene_id, posted["scene"]
    assert posted.key?("git_sha")
    assert_equal Letterbox.git_sha, posted["git_sha"]
  end

  test "a resend of one submit is posted once" do
    with_letterbox(@dir) do
      first = Playthrough::MakerLine.accept!(@game, "// a window", "t-1")
      @dir.join("maker-line-#{first.id}.json").delete
      Playthrough::MakerLine.accept!(@game, "// a window", "t-1")
    end

    assert_empty @dir.children
  end

  test "the directory is made when it is named and missing, and no draft is left behind" do
    inner = @dir.join("nested/letterbox")
    line = with_letterbox(inner) { Playthrough::MakerLine.accept!(@game, "// a window", "t-1") }

    assert_equal [ "maker-line-#{line.id}.json" ], inner.children.map { |path| path.basename.to_s }
  end

  test "a letterbox that cannot be written to is passed over, and the line is still kept" do
    blocker = @dir.join("not-a-directory")
    blocker.write("")

    line = with_letterbox(blocker.join("inside")) { Playthrough::MakerLine.accept!(@game, "// a window", "t-1") }

    assert_predicate line, :persisted?
  end

  test "a press is posted beside its line" do
    line = create(:playthrough_maker_line, :done, playthrough: @game)

    with_letterbox(@dir) { line.press!("undo") }

    posted = JSON.parse(@dir.join("maker-line-#{line.id}.press.json").read)
    assert_equal "press", posted["event"]
    assert_equal "done", posted["kind"]
    assert_equal "undo", posted["press"]
    assert_equal line.id, posted["maker_line"]
  end

  test "an answer is read back as a kind, words, a quote and a proposal" do
    line = create(:playthrough_maker_line, playthrough: @game)
    @dir.join("maker-line-#{line.id}.reply.json").write({ kind: "done", words: "A window.", quote: "A narrow window." }.to_json)

    assert_equal({ kind: "done", words: "A window.", quote: "A narrow window.", proposal: nil },
                 with_letterbox(@dir) { Letterbox.reply(line) })

    @dir.join("maker-line-#{line.id}.reply.json").write({ kind: "talk", words: "Why not?", proposal: "A window." }.to_json)
    assert_equal({ kind: "talk", words: "Why not?", quote: nil, proposal: "A window." },
                 with_letterbox(@dir) { Letterbox.reply(line) })
  end

  test "a message from the panel and a move of the switch are posted like a line, with their door" do
    chat, seat = with_letterbox(@dir) do
      [ Playthrough::MakerLine.say!(@game, "what if it rained?", "t-1"), Playthrough::MakerLine.seat!(@game, "sit_down", "t-1") ]
    end

    posted = JSON.parse(@dir.join("maker-line-#{chat.id}.json").read)
    assert_equal [ "line", "chat", "what if it rained?", nil ], posted.values_at("event", "channel", "line", "proposed_in")
    posted = JSON.parse(@dir.join("maker-line-#{seat.id}.json").read)
    assert_equal [ "line", "session", "sit_down" ], posted.values_at("event", "channel", "line")
  end

  test "what the pane sent with a message is posted under context, and a line from another door posts null" do
    context = { "screen" => "375x667", "replay" => { "id" => "r-1", "path" => "/tmp/r-1.json" } }
    sent, typed = with_letterbox(@dir) do
      [ Playthrough::MakerLine.say!(@game, "the box hides", "t-1", context: context),
        Playthrough::MakerLine.accept!(@game, "// a window", "t-2") ]
    end

    assert_equal context, JSON.parse(@dir.join("maker-line-#{sent.id}.json").read)["context"]
    posted = JSON.parse(@dir.join("maker-line-#{typed.id}.json").read)
    assert posted.key?("context")
    assert_nil posted["context"]
  end

  test "Make it so posts the press, naming the direction it made, and the direction, naming the talk" do
    talk = create(:playthrough_maker_line, :talk, playthrough: @game)

    with_letterbox(@dir) { talk.press!("make_it_so") }

    made = talk.made
    press = JSON.parse(@dir.join("maker-line-#{talk.id}.press.json").read)
    assert_equal [ "press", "chat", "talk", "make_it_so", made.id ], press.values_at("event", "channel", "kind", "press", "made")
    line = JSON.parse(@dir.join("maker-line-#{made.id}.json").read)
    assert_equal [ "line", "direction", "There is a narrow window over the stove.", talk.id ],
                 line.values_at("event", "channel", "line", "proposed_in")
  end

  test "an answer to a press is read back as its words, and the wrong shape is unreadable" do
    line = create(:playthrough_maker_line, :done, playthrough: @game, press: "undo", pressed_at: Time.current)
    path = @dir.join("maker-line-#{line.id}.press.reply.json")

    with_letterbox(@dir) do
      assert_raises(Letterbox::Unreadable) { Letterbox.press_reply(line) }
      path.write({ words: "Undone." }.to_json)
      assert_equal "Undone.", Letterbox.press_reply(line)
      [ "not json", { words: 3 }.to_json, "[]" ].each do |body|
        path.write(body)
        assert_raises(Letterbox::Unreadable, body) { Letterbox.press_reply(line) }
      end
    end
    with_letterbox(nil) { assert_raises(Letterbox::Unreadable) { Letterbox.press_reply(line) } }
  end

  test "an answer that is missing, not JSON, or the wrong shape is unreadable" do
    line = create(:playthrough_maker_line, playthrough: @game)
    path = @dir.join("maker-line-#{line.id}.reply.json")

    with_letterbox(nil) { assert_raises(Letterbox::Unreadable) { Letterbox.reply(line) } }
    with_letterbox(@dir) do
      assert_raises(Letterbox::Unreadable) { Letterbox.reply(line) }
      [ "not json", "[1, 2]", { words: "no kind" }.to_json, { kind: "done" }.to_json,
        { kind: "done", words: "A window.", quote: 3 }.to_json,
        { kind: "talk", words: "Why not?", proposal: [ "A window." ] }.to_json ].each do |body|
        path.write(body)
        assert_raises(Letterbox::Unreadable, body) { Letterbox.reply(line) }
      end
    end
  end

  private

  def with_letterbox(dir)
    had = ENV.key?(Letterbox::VARIABLE)
    previous = ENV[Letterbox::VARIABLE]
    dir.nil? ? ENV.delete(Letterbox::VARIABLE) : ENV[Letterbox::VARIABLE] = dir.to_s
    yield
  ensure
    had ? ENV[Letterbox::VARIABLE] = previous : ENV.delete(Letterbox::VARIABLE)
  end
end
