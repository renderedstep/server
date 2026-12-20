require "test_helper"

# Going back to a turn in the browser: the Maker pane's list of this game's
# checkpoints, and the two buttons on a `done` answer -- "From the door" and
# "From here". What a restore writes is `Playthrough::Checkpoint::RestoreTest`'s;
# this is the page and its two routes.
class CheckpointsControllerTest < ActionDispatch::IntegrationTest
  Letterbox = Playthrough::MakerLine::Letterbox

  # The Maker is on, and the game opened in the yard, asked Maren something
  # there, walked into the counting house and took the ledger: four
  # checkpoints, the question in the yard the door before this room.
  setup do
    @game = create(:playthrough, :in_scene)
    @yard = @game.current_location
    @yard.update!(name: "The Yard")
    @opening = Playthrough::Checkpoint.take!(@game, arrival: true)
    @door = turn!(@yard, "ask Maren about the ford")
    @house = create(:location, story: @game.story, name: "The Counting House")
    @arrived = turn!(@house, "go to the Counting House", arrival: true)
    @here = turn!(@house, "take the ledger")

    @letterbox = Pathname.new(Dir.mktmpdir("letterbox"))
    @env = ENV.to_h.slice(Letterbox::VARIABLE)
    ENV[Letterbox::VARIABLE] = @letterbox.to_s
  end

  teardown do
    @env.key?(Letterbox::VARIABLE) ? ENV[Letterbox::VARIABLE] = @env[Letterbox::VARIABLE] : ENV.delete(Letterbox::VARIABLE)
    FileUtils.remove_entry(@letterbox)
  end

  # One turn played in `room`, typed as `typed`, kept the way the engine keeps
  # one after it (`Playthrough::RustEngine.turned!`).
  def turn!(room, typed, arrival: false)
    scene = create(:scene, story: @game.story, location: room, previous_scene: @game.current_scene, typed: typed)
    @game.update!(current_location: room, current_scene: scene)
    Playthrough::Checkpoint.take!(@game, arrival: arrival)
  end

  def turn_in_hand! = create(:playthrough_command, playthrough: @game, status: "pending")

  def list = "##{Playthrough::Checkpoint::LIST}"

  test "the pane lists the game's turns newest first, under the room each was played in" do
    get playthrough_path(@game)

    assert_select "#maker_panel details.maker-checkpoints summary", text: "Go back to a turn"
    assert_select "#maker_panel details.maker-checkpoints #{list} li", count: 4
    assert_select "#{list} .maker-checkpoint-room", count: 2
    assert_select "#{list} section:first-of-type" do
      assert_select ".maker-checkpoint-room", text: "The Counting House"
      assert_select "li .maker-checkpoint-label", count: 2
      assert_select "li:first-child" do
        assert_select ".maker-checkpoint-label", text: "take the ledger"
        assert_select ".maker-checkpoint-when", text: "where you are"
        assert_select "form[action=?] button[title=?]", playthrough_checkpoint_restore_path(@game, @here),
                      "Go back to just after “take the ledger”", text: "Go back"
      end
      assert_select "li.arrival:last-child .maker-checkpoint-label", text: "arrived in The Counting House"
      # An older turn's age keeps ticking on the page (`since_controller.js`).
      assert_select "li.arrival:last-child .maker-checkpoint-when time[data-controller=since][datetime=?]",
                    @arrived.created_at.utc.iso8601
    end
    assert_select "#{list} section:last-of-type" do
      assert_select ".maker-checkpoint-room", text: "The Yard"
      assert_select "li .maker-checkpoint-label", text: "ask Maren about the ford"
      assert_select "li.arrival .maker-checkpoint-label", text: "arrived in The Yard"
    end
    assert_select "#{list} details.maker-checkpoint-earlier", count: 0
  end

  test "past the newest few, the earlier turns fold under Show earlier, still under their rooms" do
    Playthrough::Checkpoint::RECENT.times { |n| turn!(@house, "count coin #{n + 1}") }

    get playthrough_path(@game)

    assert_select "#{list} > section li", count: Playthrough::Checkpoint::RECENT
    assert_select "#{list} > section .maker-checkpoint-room", text: "The Counting House"
    assert_select "#{list} > details.maker-checkpoint-earlier" do
      assert_select "summary", text: "Show earlier (4)"
      assert_select "li", count: 4
      assert_select "section .maker-checkpoint-room", text: "The Counting House"
      assert_select "section .maker-checkpoint-room", text: "The Yard"
    end
  end

  test "going back to a turn in the middle of a room puts the game there and sends the page to itself" do
    post playthrough_checkpoint_restore_path(@game, @door)

    assert_redirected_to playthrough_path(@game)
    assert_response :see_other
    assert_equal [ @yard, @door.scene ], [ @game.reload.current_location, @game.current_scene ]
    assert @arrived.reload.abandoned?, "the arrival after it is on the dead branch"
    assert @here.reload.abandoned?

    follow_redirect!
    assert_select "#{list} li", count: 2
    assert_select "#{list} li:first-child .maker-checkpoint-when", text: "where you are"
  end

  # EVERY OTHER PAGE OPEN ON THE GAME IS SENT THE RESTORED STORY. The page
  # that pressed follows the redirect; before this, a second device kept the
  # old story until its next turn, under a thread that said the game went back.
  test "going back redraws the story and the list on every page open on the game" do
    streams = capture_turbo_stream_broadcasts(@game) { post playthrough_checkpoint_restore_path(@game, @door) }

    assert_equal [ %w[replace turn_log], [ "replace", Playthrough::Checkpoint::LIST ] ],
                 streams.map { |s| [ s["action"], s["target"] ] }
    log = Nokogiri::HTML.fragment(streams.first.at_css("template").inner_html)
    assert_includes log.at_css("p.place").text, "The Yard", "the redrawn story stands where the game went back to"
  end

  test "a way back pressed on a done answer redraws the story on every page too" do
    line = create(:playthrough_maker_line, :done, playthrough: @game)

    streams = capture_turbo_stream_broadcasts(@game) do
      post playthrough_maker_line_press_path(@game, line), params: { press: "from_the_door" }, as: :turbo_stream
    end

    assert_includes streams.map { |s| [ s["action"], s["target"] ] }, %w[replace turn_log]
    log = streams.find { |s| s["target"] == "turn_log" }.at_css("template").inner_html
    assert_includes Nokogiri::HTML.fragment(log).at_css("p.place").text, "The Yard"
  end

  # THE END NOTICE SAYS WHAT IS TRUE. Here the Maker's "Go back to a turn"
  # re-opens an ended game, so the notice says so and never that there is no
  # way back -- and going back does re-open it.
  test "an ended game with the Maker on is told it can go back, and going back re-opens it" do
    @game.end!

    get playthrough_path(@game)

    notice = css_select("#turn_log .notice").map(&:text).join(" ")
    assert_includes notice, Playthrough::EndNotice::GO_BACK
    assert_no_match(/no way back/, notice)

    post playthrough_checkpoint_restore_path(@game, @door)
    assert_not_predicate @game.reload, :over?
    follow_redirect!
    assert_select "#turn_log input[name=command][type=text]", 1
  end

  test "an ended game nobody can go back into is not told it can" do
    @game.end!
    ENV.delete(Letterbox::VARIABLE)

    get playthrough_path(@game)

    notice = css_select("#turn_log .notice").map(&:text).join(" ")
    assert_not_includes notice, Playthrough::EndNotice::GO_BACK
    assert_no_match(/no way back/, notice)
  end

  test "a turn in hand refuses the restore, writes nothing, and the list says why" do
    turn_in_hand!

    post playthrough_checkpoint_restore_path(@game, @door), as: :turbo_stream

    assert_response :conflict
    assert_equal @house, @game.reload.current_location
    assert_not @here.reload.abandoned?
    stream = Nokogiri::HTML.fragment(response.body).at_css("turbo-stream")
    assert_equal [ "replace", Playthrough::Checkpoint::LIST ], [ stream["action"], stream["target"] ]
    assert_includes stream.to_html, Playthrough::Checkpoint::Restore::REFUSALS.fetch(:turn_in_hand)
  end

  test "a game with no pane, or another game's checkpoint, is not found" do
    other = Playthrough::Checkpoint.take!(create(:playthrough, :in_scene), arrival: true)
    post playthrough_checkpoint_restore_path(@game, other)
    assert_response :not_found

    ENV.delete(Letterbox::VARIABLE)
    post playthrough_checkpoint_restore_path(@game, @door)
    assert_response :not_found
    assert_equal @house, @game.reload.current_location
  end

  # THE BUTTONS ON A DONE ANSWER.

  test "a done answer offers From the door and From here beside Undo and Carry on" do
    line = create(:playthrough_maker_line, :done, playthrough: @game)

    get playthrough_path(@game)

    assert_select "##{line.dom_id_in(:thread)} .sheet-actions" do
      assert_select "input[type=submit]", count: 4
      assert_select "input.maker-go-back[value=?][title=?]", "From the door", "Go back to just after “ask Maren about the ford”"
      assert_select "input.maker-go-back[value=?][title=?]", "From here", "Go back to just after “take the ledger”"
    end
  end

  test "From the door goes back to the turn before this room was walked into, and the press is kept" do
    line = create(:playthrough_maker_line, :done, playthrough: @game)

    post playthrough_maker_line_press_path(@game, line), params: { press: "from_the_door" }, as: :turbo_stream

    assert_redirected_to playthrough_path(@game)
    assert_equal "from_the_door", line.reload.press
    assert_equal [ @yard, @door.scene ], [ @game.reload.current_location, @game.current_scene ]
    assert @arrived.reload.abandoned?
  end

  test "From here goes back to the turn just before the line was said" do
    line = create(:playthrough_maker_line, :done, playthrough: @game)
    travel 1.minute
    turn!(@house, "read the ledger")

    post playthrough_maker_line_press_path(@game, line), params: { press: "from_here" }

    assert_redirected_to playthrough_path(@game)
    assert_equal "from_here", line.reload.press
    assert_equal [ @house, @here.scene ], [ @game.reload.current_location, @game.current_scene ]
  end

  test "a line said in the room the game opened in offers From here and no door" do
    line = create(:playthrough_maker_line, :done, playthrough: @game)
    line.update_columns(created_at: @door.created_at)

    get playthrough_path(@game)
    assert_select "##{line.dom_id_in(:thread)} input.maker-go-back[value=?][title=?]", "From here",
                  "Go back to just after “ask Maren about the ford”"
    assert_select "##{line.dom_id_in(:thread)} input.maker-go-back[value=?]", "From the door", count: 0
  end

  test "an answer with no checkpoint before it offers no way back, and refuses one" do
    line = create(:playthrough_maker_line, :done, playthrough: @game)
    line.update_columns(created_at: @opening.created_at - 1.minute)

    get playthrough_path(@game)
    assert_select "##{line.dom_id_in(:thread)} .sheet-actions input[type=submit]", count: 2
    assert_select "##{line.dom_id_in(:thread)} input.maker-go-back", count: 0

    post playthrough_maker_line_press_path(@game, line), params: { press: "from_the_door" }, as: :turbo_stream
    assert_response :conflict
    assert_nil line.reload.press
  end

  test "a way back refused for a turn in hand keeps no press, and the answer says why" do
    line = create(:playthrough_maker_line, :done, playthrough: @game)
    turn_in_hand!

    post playthrough_maker_line_press_path(@game, line), params: { press: "from_the_door", place: "thread" },
                                                         as: :turbo_stream

    assert_response :conflict
    assert_nil line.reload.press
    assert_equal @house, @game.reload.current_location
    streams = Nokogiri::HTML.fragment(response.body).css("turbo-stream")
    assert_equal [ line.dom_id_in(:thread) ], streams.map { |s| s["target"] },
                 "redrawn in the panel, the one place it is drawn, with its reason focused"
    streams.each do |stream|
      reason = Nokogiri::HTML.fragment(stream.at_css("template").inner_html).at_css("p.maker-refusal[autofocus][tabindex='-1']")
      assert_equal Playthrough::Checkpoint::Restore::REFUSALS.fetch(:turn_in_hand), reason&.text
    end
  end

  test "each press form says which place it was drawn in, and that is the panel" do
    create(:playthrough_maker_line, :done, playthrough: @game).then do |line|
      get playthrough_path(@game)
      assert_select "##{line.dom_id_in(:thread)} form input[name=place][value=?]", "thread", count: 4
      assert_select "form input[name=place][value=?]", "log", count: 0
    end
  end
end
