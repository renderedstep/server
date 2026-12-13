require "test_helper"

# A COPY OF THE APP FOR ONE STORY, from the browser: `SINGLE_STORY` set, the
# root is that story and every other story is a 404; unset, nothing changes.
# `SingleStory`'s header has the design.
class SingleStoryPagesTest < ActionDispatch::IntegrationTest
  setup do
    @story = create(:story, title: "The Pit")
    create(:character, story: @story, is_protagonist: true)
    create(:location, story: @story)

    @other = create(:story, title: "Elsewhere")
    create(:character, story: @other, is_protagonist: true)
    create(:location, story: @other)
  end

  def with_single_story(title = @story.title)
    prior = ENV["SINGLE_STORY"]
    ENV["SINGLE_STORY"] = title
    yield
  ensure
    prior.nil? ? ENV.delete("SINGLE_STORY") : ENV["SINGLE_STORY"] = prior
  end

  # A game of `story` as its own protagonist, in its own opening room.
  def game_of(story, **attributes)
    create(:playthrough, story: story, character: story.protagonist,
                         current_location: story.locations.first, **attributes)
  end

  # --- unset -----------------------------------------------------------------

  test "unset, the root lists every story and /start is not there" do
    get root_path
    assert_response :success
    assert_select "h2", text: @story.title
    assert_select "h2", text: @other.title

    get start_path
    assert_response :not_found
  end

  test "unset, a game of any story plays and its way back is the story list" do
    post playthroughs_path, params: { story_id: @other.id }
    game = Playthrough.last
    assert_redirected_to playthrough_path(game)

    get playthrough_path(game)
    assert_response :success
    assert_select "a[href=?]", root_path, text: /all stories/
  end

  # --- set -------------------------------------------------------------------

  test "set, with no game the root is the story's start page and nothing else" do
    with_single_story do
      get root_path
      assert_response :success
      assert_select "h1", text: @story.title
      assert_select "title", text: @story.title
      assert_select "form.play-mode input[name=story_id][value=?]", @story.id.to_s
      assert_select "form.play-mode", count: 1
      assert_no_match @other.title, response.body
    end
  end

  test "set, starting the story opens its game, and the root then opens into it" do
    with_single_story do
      post playthroughs_path, params: { story_id: @story.id }
      game = Playthrough.last
      assert_equal @story, game.story
      assert_redirected_to playthrough_path(game)

      get root_path
      assert_redirected_to playthrough_path(game, anchor: "bottom")

      get playthrough_path(game)
      assert_response :success
      assert_select "a[href=?]", start_path, text: /start/
      assert_select "a", text: /all stories/, count: 0

      get start_path
      assert_response :success
      assert_select "a[href=?]", playthrough_path(game, anchor: "bottom"), text: /Resume/
      assert_select "form.play-mode", count: 1
    end
  end

  test "set, a finished game is not opened into" do
    with_single_story do
      game_of(@story, ended_at: Time.current)

      get root_path
      assert_response :success
      assert_select "form.play-mode", count: 1
    end
  end

  test "set, another story's pages and starting it answer 404" do
    other_game = game_of(@other)

    with_single_story do
      assert_no_difference -> { Playthrough.count } do
        post playthroughs_path, params: { story_id: @other.id }
      end
      assert_response :not_found

      get playthrough_path(other_game)
      assert_response :not_found

      get playthrough_story_so_far_path(other_game)
      assert_response :not_found

      post playthrough_turns_path(other_game), params: { command: "look" }
      assert_response :not_found

      Playthrough::Debug.stub(:enabled?, true) do
        get story_map_path(@other)
        assert_response :not_found

        get playthrough_debug_path(other_game)
        assert_response :not_found
      end
    end
  end

  test "set, this story's debug view still answers at its own address" do
    game = game_of(@story)

    with_single_story do
      Playthrough::Debug.stub(:enabled?, true) do
        get playthrough_debug_path(game)
        assert_response :success

        get story_map_path(@story)
        assert_response :success
      end
    end
  end

  test "set to a title the database does not have, the start page says so" do
    with_single_story("Nowhere") do
      get root_path
      assert_response :success
      assert_match "Nowhere", response.body
      assert_select "form.play-mode", count: 0
    end
  end

  # --- the engine API --------------------------------------------------------

  test "set, the engine API lists and starts only the story" do
    _player, token = Player.invite!("Ada")
    auth = { "Authorization" => "Bearer #{token}" }

    with_single_story do
      get api_v1_worlds_path, headers: auth, as: :json
      assert_response :success
      assert_equal [ @story.id.to_s ], JSON.parse(response.body)["worlds"].map { |world| world["id"].to_s }

      post api_v1_games_path, params: { world: @other.id.to_s }, headers: auth, as: :json
      assert_response :not_found

      post api_v1_games_path, params: { world: @story.id.to_s }, headers: auth, as: :json
      assert_response :created
    end
  end
end
