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

  test "an answer is read back as a kind, words and a quote" do
    line = create(:playthrough_maker_line, playthrough: @game)
    @dir.join("maker-line-#{line.id}.reply.json").write({ kind: "done", words: "A window.", quote: "A narrow window." }.to_json)

    assert_equal({ kind: "done", words: "A window.", quote: "A narrow window." }, with_letterbox(@dir) { Letterbox.reply(line) })
  end

  test "an answer that is missing, not JSON, or the wrong shape is unreadable" do
    line = create(:playthrough_maker_line, playthrough: @game)
    path = @dir.join("maker-line-#{line.id}.reply.json")

    with_letterbox(nil) { assert_raises(Letterbox::Unreadable) { Letterbox.reply(line) } }
    with_letterbox(@dir) do
      assert_raises(Letterbox::Unreadable) { Letterbox.reply(line) }
      [ "not json", "[1, 2]", { words: "no kind" }.to_json, { kind: "done" }.to_json,
        { kind: "done", words: "A window.", quote: 3 }.to_json ].each do |body|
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
