require "test_helper"

# Going back to an arrival in the browser: the Maker pane's list of this game's
# checkpoints, and the two buttons on a `done` answer -- "From the door" and
# "From here". What a restore writes is `Playthrough::Checkpoint::RestoreTest`'s;
# this is the page and its two routes.
class CheckpointsControllerTest < ActionDispatch::IntegrationTest
  Letterbox = Playthrough::MakerLine::Letterbox

  # The Maker is on, and the game arrived in the yard, then walked into the
  # counting house: two checkpoints, the yard's the door before this one.
  setup do
    @game = create(:playthrough, :in_scene)
    @yard = @game.current_location
    @yard.update!(name: "The Yard")
    @door = Playthrough::Checkpoint.take!(@game)
    @house = create(:location, story: @game.story, name: "The Counting House")
    inside = create(:scene, story: @game.story, location: @house, previous_scene: @game.current_scene)
    @game.update!(current_location: @house, current_scene: inside)
    @here = Playthrough::Checkpoint.take!(@game)

    @letterbox = Pathname.new(Dir.mktmpdir("letterbox"))
    @env = ENV.to_h.slice(Letterbox::VARIABLE)
    ENV[Letterbox::VARIABLE] = @letterbox.to_s
  end

  teardown do
    @env.key?(Letterbox::VARIABLE) ? ENV[Letterbox::VARIABLE] = @env[Letterbox::VARIABLE] : ENV.delete(Letterbox::VARIABLE)
    FileUtils.remove_entry(@letterbox)
  end

  def turn_in_hand! = create(:playthrough_command, playthrough: @game, status: "pending")

  test "the pane lists the game's arrivals newest first, the newest where it stands" do
    get playthrough_path(@game)

    assert_select "#maker_panel details.maker-checkpoints ##{Playthrough::Checkpoint::LIST} li", count: 2
    assert_select "##{Playthrough::Checkpoint::LIST} li:first-child" do
      assert_select ".maker-checkpoint-room", text: "The Counting House"
      assert_select ".maker-checkpoint-when", text: "where you are"
      assert_select "form[action=?] button", playthrough_checkpoint_restore_path(@game, @here), text: "Go back"
    end
    assert_select "##{Playthrough::Checkpoint::LIST} li:last-child .maker-checkpoint-room", text: "The Yard"
  end

  test "going back puts the game at the arrival and sends the page to itself" do
    post playthrough_checkpoint_restore_path(@game, @door)

    assert_redirected_to playthrough_path(@game)
    assert_response :see_other
    assert_equal @yard, @game.reload.current_location
    assert @here.reload.abandoned?, "the arrival after it is on the dead branch"

    follow_redirect!
    assert_select "##{Playthrough::Checkpoint::LIST} li", count: 1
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
    other = Playthrough::Checkpoint.take!(create(:playthrough, :in_scene))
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
      assert_select "input.maker-go-back[value=?][title=?]", "From the door", "Go back to arriving in The Yard"
      assert_select "input.maker-go-back[value=?][title=?]", "From here", "Go back to arriving in The Counting House"
    end
  end

  test "From the door goes back to the arrival before this one, and the press is kept" do
    line = create(:playthrough_maker_line, :done, playthrough: @game)

    post playthrough_maker_line_press_path(@game, line), params: { press: "from_the_door" }, as: :turbo_stream

    assert_redirected_to playthrough_path(@game)
    assert_equal "from_the_door", line.reload.press
    assert_equal @yard, @game.reload.current_location
    assert @here.reload.abandoned?
  end

  test "From here goes back to the arrival the game stands in" do
    line = create(:playthrough_maker_line, :done, playthrough: @game)
    @game.update!(current_scene: create(:scene, story: @game.story, location: @house, previous_scene: @game.current_scene))

    post playthrough_maker_line_press_path(@game, line), params: { press: "from_here" }

    assert_redirected_to playthrough_path(@game)
    assert_equal "from_here", line.reload.press
    assert_equal [ @house, @here.scene ], [ @game.reload.current_location, @game.current_scene ]
  end

  test "an answer with no arrival before it offers no way back, and refuses one" do
    line = create(:playthrough_maker_line, :done, playthrough: @game)
    line.update_columns(created_at: @door.created_at - 1.minute)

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
    assert_equal [ line.dom_id_in(:thread), line.dom_id_in(:log) ], streams.map { |s| s["target"] },
                 "the place pressed from comes first, so its reason is the one Turbo focuses"
    streams.each do |stream|
      reason = Nokogiri::HTML.fragment(stream.at_css("template").inner_html).at_css("p.maker-refusal[autofocus][tabindex='-1']")
      assert_equal Playthrough::Checkpoint::Restore::REFUSALS.fetch(:turn_in_hand), reason&.text
    end
  end

  test "each press form says which place it was drawn in" do
    create(:playthrough_maker_line, :done, playthrough: @game).then do |line|
      get playthrough_path(@game)
      %i[log thread].each do |place|
        assert_select "##{line.dom_id_in(place)} form input[name=place][value=?]", place.to_s, count: 4
      end
    end
  end
end
