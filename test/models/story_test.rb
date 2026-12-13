require "test_helper"

class StoryTest < ActiveSupport::TestCase
  def setup
    @universe = create(:universe, :fantasy)
    @story = build(:story,
      title: "The Great Adventure",
      genre: "fantasy",
      preface: "In a world of magic and wonder...",
      summary: "A hero's journey begins",
      start_time: Time.current,
      universe: @universe
    )
  end

  test "should be valid with valid attributes" do
    assert @story.valid?
  end

  test "should require title" do
    @story.title = nil
    assert_not @story.valid?
    assert_includes @story.errors[:title], "can't be blank"
  end

  test "should require genre" do
    @story.genre = nil
    assert_not @story.valid?
    assert_includes @story.errors[:genre], "can't be blank"
  end

  test "should require preface" do
    @story.preface = nil
    assert_not @story.valid?
    assert_includes @story.errors[:preface], "can't be blank"
  end

  test "should require summary" do
    @story.summary = nil
    assert_not @story.valid?
    assert_includes @story.errors[:summary], "can't be blank"
  end

  test "should require start_time" do
    @story.start_time = nil
    assert_not @story.valid?
    assert_includes @story.errors[:start_time], "can't be blank"
  end

  test "should have many characters" do
    @story.save!
    character = create(:character, :protagonist, story: @story)
    assert_includes @story.characters, character
  end

  test "should have many locations" do
    @story.save!
    location = create(:location, story: @story, name: "Village Square")
    assert_includes @story.locations, location
  end

  test "should have many scenes" do
    @story.save!
    location = create(:location, story: @story, name: "Village Square")
    scene = create(:scene, story: @story, location: location)
    assert_includes @story.scenes, scene
  end

  test "should have many interactions through characters" do
    @story.save!
    character = create(:character, story: @story)
    interaction = create(:interaction, character: character)
    other_interaction = create(:interaction)

    assert_includes @story.interactions, interaction
    assert_not_includes @story.interactions, other_interaction
  end

  test "destroy removes characters and their interactions without raising" do
    @story.save!
    character = create(:character, story: @story)
    interaction = create(:interaction, character: character)

    assert_nothing_raised { @story.destroy }
    assert_not Character.exists?(character.id)
    assert_not Interaction.exists?(interaction.id)
  end

  test "should have many playthroughs" do
    @story.save!
    playthrough = create(:playthrough, story: @story)
    assert_includes @story.playthroughs, playthrough
  end

  test "should have one protagonist" do
    @story.save!
    assert_nil @story.protagonist

    protagonist = create(:character, :protagonist, story: @story)
    create(:character, story: @story)

    assert_equal protagonist, @story.reload.protagonist
  end

  # --- the story's clock ---------------------------------------------------

  test "a story nobody has played is at its own start time" do
    story = create(:story, start_time: Time.utc(2026, 8, 31, 23, 0, 0))

    assert_equal story.start_time, story.clock
  end

  # A game standing at `minutes` past the story's start: a scene at that story
  # time, made the game's current one, as a turn that took that long leaves it.
  def stand_at(story, minutes, playthrough: create(:playthrough, story: story))
    scene = create(:scene, story: story, location: create(:location, story: story),
                           story_timestamp: story.start_time + minutes.minutes)
    playthrough.update!(current_scene: scene)
    playthrough
  end

  # Points a game back at `scene`, as a restore to the checkpoint taken there
  # does, leaving every scene played after it where it is: a dead branch.
  def restore_to(playthrough, scene) = playthrough.update!(current_scene: scene)

  test "the clock is the latest story moment any game stands at" do
    story = create(:story, start_time: Time.utc(2026, 8, 31, 23, 0, 0))
    stand_at(story, 20)
    stand_at(story, 240)
    stand_at(story, 90)

    assert_equal story.start_time + 4.hours, story.clock
  end

  test "a scene no game stands on is not on the clock" do
    story = create(:story, start_time: Time.utc(2026, 8, 31, 23, 0, 0))
    create(:scene, story: story, location: create(:location, story: story),
                   story_timestamp: story.start_time + 4.hours)

    assert_equal story.start_time, story.clock
  end

  test "an ended game still stands where it ended" do
    story = create(:story, start_time: Time.utc(2026, 8, 31, 23, 0, 0))
    stand_at(story, 90).update!(ended_at: Time.current)

    assert_equal story.start_time + 90.minutes, story.clock
  end

  # THE WORLD CLOCK SKIPS DEAD BRANCHES -- the Ruby side of the engine's
  # `tests/world_clock.rs`, case for case. A restore keeps the turns it
  # abandons; no game stands on them, so nothing comes due over them.

  # A world whose mechanic runs on the hour, starting five minutes before one,
  # with an event scheduled half an hour in.
  def the_moving_city
    story = create(:story, start_time: Time.utc(2026, 8, 31, 22, 55, 0))
    create(:world_mechanic, :hourly, story: story)
    create(:world_event, :scheduled, story: story, summary: "The bell rings the half hour.",
                                     scheduled_for: story.start_time + 30.minutes)
    story
  end

  def mechanic_runs(story) = story.world_mechanics.where.not(last_run_at: nil).count
  def fired(story) = story.world_events.where.not(scheduled_for: nil).where.not(fired_at: nil).count
  def minutes_in(story, time) = ((time - story.start_time) / 60).round

  test "a dead branch later than every game does not move the world clock" do
    story = the_moving_city
    game = stand_at(story, 0)
    checkpoint = game.current_scene
    stand_at(story, 120, playthrough: game)
    restore_to(game, checkpoint)

    story.catch_up_world!
    assert_equal 0, mechanic_runs(story), "no hour has come on the game's line"
    assert_equal 0, fired(story), "the half hour has not come on the game's line"

    stand_at(story, 40, playthrough: game)
    story.catch_up_world!
    assert_equal 1, mechanic_runs(story), "the hour came on the game's own line"
    assert_equal 1, fired(story), "and the half hour with it"
    assert_equal 40, minutes_in(story, story.world_events.where.not(scheduled_for: nil).sole.fired_at),
                 "fired at the game's own time, not the dead branch's"
    assert_equal 5, minutes_in(story, story.world_mechanics.sole.last_run_at),
                 "run for the one hour the game reached, not the dead branch's two"
  end

  test "the world clock is the furthest any game stands" do
    story = the_moving_city
    stand_at(story, 0)
    stand_at(story, 120)

    story.catch_up_world!
    assert_equal 1, mechanic_runs(story), "the hour came for everybody"
    assert_equal 1, fired(story), "and the half hour"
  end

  test "a dead branch is left out and every live game kept" do
    story = the_moving_city
    restored = stand_at(story, 0)
    checkpoint = restored.current_scene
    stand_at(story, 120, playthrough: restored)
    restore_to(restored, checkpoint)
    stand_at(story, 40)

    story.catch_up_world!
    assert_equal 1, mechanic_runs(story), "the other game is past the hour"
    assert_equal 1, fired(story), "and past the half hour"
    assert_equal 5, minutes_in(story, story.world_mechanics.sole.last_run_at),
                 "the one hour the live games reached, not the dead branch's two"
    assert_equal 40, minutes_in(story, story.world_events.where.not(scheduled_for: nil).sole.fired_at),
                 "at the furthest live game's time"
  end

  # The clock has nothing to do with when anybody had a browser open, which is
  # the whole reason it exists.
  test "the clock does not move with the wall clock" do
    story = create(:story, start_time: Time.utc(2026, 8, 31, 23, 0, 0))

    travel 3.weeks do
      assert_equal story.start_time, story.clock
    end
  end

  test "another story's scenes are not on this story's clock" do
    story = create(:story, start_time: Time.utc(2026, 8, 31, 23, 0, 0))
    other = create(:story, start_time: Time.utc(2026, 8, 31, 23, 0, 0))
    create(:scene, story: other, location: create(:location, story: other),
                   story_timestamp: other.start_time + 10.days)

    assert_equal story.start_time, story.clock
  end

  test "catch_up_world! runs the story's mechanics" do
    story = create(:story, start_time: Time.utc(2026, 8, 31, 23, 0, 0))
    mechanic = create(:world_mechanic, story: story)
    stand_at(story, 120)

    story.catch_up_world!

    assert_equal Time.utc(2026, 9, 1, 0, 0, 0), mechanic.reload.last_run_at
  end

  # --- THE SCHEDULE, AND THE CLOCK THAT FIRES IT (the captain's Call 8) -------

  test "catch_up_world! fires every scheduled event the clock has reached, once" do
    story = create(:story, start_time: Time.utc(2026, 8, 31, 23, 0, 0))
    soon = create(:world_event, :scheduled, story: story, summary: "the plaster stops falling",
                                            scheduled_for: story.start_time + 5.minutes)
    later = create(:world_event, :scheduled, story: story, summary: "Grenn comes for the rent",
                                             scheduled_for: story.start_time + 8.hours)
    stand_at(story, 10)

    assert_equal [ soon ], story.catch_up_world!

    assert_equal story.start_time + 10.minutes, soon.reload.fired_at
    assert_nil later.reload.fired_at

    assert_empty story.catch_up_world!
    assert_equal story.start_time + 10.minutes, soon.reload.fired_at
  end

  # A SCHEDULE IS DUE ON THE STORY'S OWN CLOCK, which is the whole point of it:
  # a world nobody has played has not reached its own midnight, whatever the
  # wall clock says.
  test "an hour the story has not reached fires nothing" do
    story = create(:story, start_time: Time.utc(2026, 8, 31, 23, 0, 0))
    event = create(:world_event, :scheduled, story: story, scheduled_for: story.start_time + 5.minutes)

    assert_empty story.catch_up_world!
    assert_nil event.reload.fired_at
  end

  test "should have many world mechanics, destroyed with the story" do
    story = create(:story)
    create(:world_mechanic, story: story)

    assert_difference -> { WorldMechanic.count }, -1 do
      story.destroy
    end
  end

  test "should belong to universe" do
    assert_equal @universe, @story.universe
  end
  # --- what the player starts out holding -------------------------------------
  #
  # World data, not anybody's progress: `characters[].items` under the
  # protagonist in a seed file, held by the protagonist row, carried by nobody.
  # It is the inventory's counterpart of `#opening_location` -- the one thing
  # every playthrough of a world begins from.

  test "the starting inventory is what the protagonist holds" do
    story = create(:story)
    protagonist = create(:character, :protagonist, story: story)
    daybook = create(:item, character: protagonist, name: "Ward Office 12 daybook")

    assert_equal [ daybook ], story.starting_inventory.to_a
  end

  test "what one of the world's own people holds is not the starting inventory" do
    story = create(:story)
    create(:character, :protagonist, story: story)
    landlord = create(:character, story: story, fullname: "Grenn Ollivar")
    create(:item, character: landlord, name: "Iron Ledger")

    assert_empty story.starting_inventory
  end

  # A GENERATED WORLD HAS NONE, and legitimately: only `WorldSeed::Loader` ever
  # writes a protagonist item, so `rake game:new` produces a story whose player
  # starts with empty hands.
  test "a story with no protagonist has no starting inventory rather than raising" do
    assert_empty create(:story).starting_inventory
  end

  test "what a party is carrying is not the starting inventory either" do
    story = create(:story)
    protagonist = create(:character, :protagonist, story: story)
    played = create(:playthrough, story: story, character: protagonist)
    create(:item, :carried, playthrough: played, name: "Brass Key")

    assert_empty story.starting_inventory
  end
end
