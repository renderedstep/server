require "test_helper"

# `WRITING_MODE`, from the browser: unset, Play offers both ways a game is
# told; `off`, Play offers none, starts a narrated game, and a request for a
# game the player narrates is a 404 -- while a stored one is left as it is.
# `WritingMode`'s header has the design. (Writing mode's own pages, the
# revisions and the story so far, are `WritingModeControllerTest`'s.)
class WritingModeSettingTest < ActionDispatch::IntegrationTest
  setup do
    @story = create(:story, title: "The Pit")
    create(:character, story: @story, is_protagonist: true)
    create(:location, story: @story)
  end

  def with_env(key, value)
    prior = ENV[key]
    ENV[key] = value
    yield
  ensure
    prior.nil? ? ENV.delete(key) : ENV[key] = prior
  end

  def with_writing_mode_off(&) = with_env("WRITING_MODE", "off", &)

  def game(**attributes)
    create(:playthrough, story: @story, character: @story.protagonist,
                         current_location: @story.locations.first, **attributes)
  end

  # --- unset -----------------------------------------------------------------

  # Starting one is `PlayerNarratesControllerTest`'s, on the engine.
  test "unset, Play offers the choice" do
    get root_path
    assert_select "form.play-mode input[type=radio][name=mode][value=narrated]"
    assert_select "form.play-mode input[type=radio][name=mode][value=player_narrates]"
    assert_includes response.body, "the game acts, you write"
  end

  test "unset, the start page of a copy for one story offers the choice" do
    with_env("SINGLE_STORY", @story.title) do
      get start_path
      assert_select "form.play-mode input[type=radio][name=mode][value=player_narrates]"
    end
  end

  # --- off -------------------------------------------------------------------

  test "off, the story list's Play has no choice and starts a narrated game" do
    with_writing_mode_off do
      get root_path
      assert_select "form.play-mode input[type=submit][value=Play]"
      assert_select "form.play-mode input[name=mode]", count: 0
      assert_not_includes response.body, "the game acts, you write"
      assert_not_includes response.body, "you type, the narrator writes"

      post playthroughs_path, params: { story_id: @story.id }
      assert_redirected_to Playthrough.last
      assert_equal "narrated", Playthrough.last.mode
    end
  end

  test "off, a copy for one story's start page has no choice" do
    with_writing_mode_off do
      with_env("SINGLE_STORY", @story.title) do
        get start_path
        assert_response :success
        assert_select "form.play-mode input[type=submit][value=Play]"
        assert_select "form.play-mode input[name=mode]", count: 0
        assert_not_includes response.body, "the game acts, you write"
      end
    end
  end

  test "off, a request for a game the player narrates is a 404 and starts nothing" do
    with_writing_mode_off do
      assert_no_difference -> { Playthrough.count } do
        post playthroughs_path, params: { story_id: @story.id, mode: "player_narrates" }
      end
      assert_response :not_found

      post playthroughs_path, params: { story_id: @story.id, mode: "narrated" }
      assert_equal "narrated", Playthrough.last.mode
    end
  end

  test "off, a narrated game's page offers no way into the game the player narrates" do
    playthrough = game

    with_writing_mode_off do
      get playthrough_path(playthrough)
      assert_response :success
      assert_select "input[name=command][type=text]"
      assert_select "form[action=?]", act_playthrough_turns_path(playthrough), count: 0
      assert_select "input[name=mode][value=player_narrates]", count: 0
      assert_not_includes response.body, "the game acts, you write"
    end
  end

  test "off, a stored game the player narrates is left as it is and still opens" do
    playthrough = game(mode: "player_narrates")

    with_writing_mode_off do
      get playthrough_path(playthrough)
      assert_response :success
      assert_equal "player_narrates", playthrough.reload.mode
    end
  end

  test "off, the end of a game the player narrates starts a narrated one" do
    playthrough = game(mode: "player_narrates", ended_at: Time.current)

    get playthrough_path(playthrough)
    assert_select "input[type=hidden][name=mode][value=player_narrates]"

    with_writing_mode_off do
      get playthrough_path(playthrough)
      assert_select "input[type=hidden][name=mode][value=narrated]"
      assert_select "input[name=mode][value=player_narrates]", count: 0
    end
  end
end
