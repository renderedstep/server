require "test_helper"

# `Playthrough::Checkpoint` is one game as it stood after a turn: the rows a
# later turn updates in place, copied whole; the highest id of each table it
# only appends to; and the story's clockwork. These pin what it copies, that
# it agrees with the playthrough package about what a game's tables are, what
# it is called, and what it goes with. That every turn takes one is
# `Playthrough::CheckpointTakingTest`'s, on the engine.
class Playthrough::CheckpointTest < ActiveSupport::TestCase
  setup do
    @game = create(:playthrough, :started)
    @story = @game.story
    @room = @game.current_location
  end

  test "every table of a game's own is sorted once by what a restore does with it" do
    assert_equal({ unsorted: [], unknown: [], twice: [] }, Playthrough::Checkpoint.unsorted)
  end

  test "a checkpoint copies the rows a later turn changes, as they stood" do
    foe = create(:character, story: @story, location: @room)
    vitals = Playthrough::Vitals.instantiate!(@game, @game.character)
    vitals.update!(hp_current: 7)
    state = create(:playthrough_npc_state, playthrough: @game, character: foe, location: @room, following: true)
    coin = create(:item, :carried, name: "copper coin", playthrough: @game, location: nil, character: nil)

    checkpoint = Playthrough::Checkpoint.take!(@game, arrival: false)

    assert_equal [ [ vitals.id, 7 ] ], checkpoint.rows("playthrough_vitals").map { |row| [ row["id"], row["hp_current"] ] }
    assert_equal [ [ state.id, 1 ] ], checkpoint.rows("playthrough_npc_states").map { |row| [ row["id"], row["following"] ] }
    assert_equal [ coin.id ], checkpoint.rows("items").pluck("id")
    assert_empty checkpoint.rows("playthrough_due_endings")
    # A later turn's change does not reach a checkpoint already taken.
    vitals.update!(hp_current: 2)
    assert_equal 7, checkpoint.reload.rows("playthrough_vitals").sole["hp_current"]
  end

  test "a checkpoint marks the highest id of every table a game only appends to" do
    blow = create(:playthrough_blow, playthrough: @game)
    other = create(:playthrough_blow)

    checkpoint = Playthrough::Checkpoint.take!(@game, arrival: false)

    # Read across the whole table: a row of this game written later has a
    # higher id than any row anybody had written by now.
    assert_equal [ blow.id, other.id ].max, checkpoint.mark("playthrough_blows")
    assert_equal 0, checkpoint.mark("playthrough_rests")
    assert_equal (Playthrough::Checkpoint::CUT_BACK + %w[items world_events]).sort, checkpoint.payload["marks"].keys.sort
  end

  test "a checkpoint keeps where the game stood and the story's clockwork" do
    scene = create(:scene, story: @story, location: @room)
    @game.update!(current_scene: scene)
    @room.mark_protagonist_visit!(scene.story_timestamp)
    mechanic = create(:world_mechanic, story: @story, last_run_at: scene.story_timestamp)

    checkpoint = Playthrough::Checkpoint.take!(@game, arrival: false)

    assert_equal [ @room, scene, scene.story_timestamp ], [ checkpoint.location, checkpoint.scene, checkpoint.story_timestamp ]
    assert_equal [ @room.id, scene.id, nil ], checkpoint.stood.values_at("current_location_id", "current_scene_id", "ended_at")
    assert_equal Playthrough::Checkpoint::VERSION, checkpoint.payload["version"]
    progress = checkpoint.payload["progress"]
    assert_predicate progress.dig("locations", @room.id.to_s), :present?
    assert_predicate progress.dig("world_mechanics", mechanic.id.to_s), :present?
    assert_equal({}, progress["world_events"])
  end

  test "a checkpoint is called by what was typed, an arrival by its room" do
    @room.update!(name: "The Yard")
    @game.update!(current_scene: create(:scene, story: @story, location: @room, typed: "take the ledger"))

    turn = Playthrough::Checkpoint.take!(@game, arrival: false)
    arrival = Playthrough::Checkpoint.take!(@game, arrival: true)

    assert_equal [ false, true ], [ turn.arrival?, arrival.arrival? ]
    assert_equal [ "take the ledger", "arrived in The Yard" ], [ turn.label, arrival.label ]
    assert_equal "Go back to just after “take the ledger”", turn.going_back
    assert_equal "Go back to arriving in The Yard", arrival.going_back
    # A turn whose scene nobody typed (or that has no scene) still says where it was.
    turn.update!(scene: nil)
    assert_equal "a turn in The Yard", turn.label
  end

  test "a list is cut into runs under the room each was taken in, a room walked back into twice" do
    house = create(:location, story: @story)
    taken = [ @room, @room, house, @room ].map { |room| create(:playthrough_checkpoint, playthrough: @game, location: room) }

    runs = Playthrough::Checkpoint.by_room(taken.reverse)

    assert_equal [ @room, house, @room ], runs.map(&:first)
    assert_equal [ [ taken[3] ], [ taken[2] ], [ taken[1], taken[0] ] ], runs.map(&:last)
  end

  test "a game's checkpoints go with the game, and a checkpoint with its room or its scene" do
    scene = create(:scene, story: @story, location: @room)
    @game.update!(current_scene: scene)
    kept = Playthrough::Checkpoint.take!(@game, arrival: false)
    on_scene = Playthrough::Checkpoint.take!(@game, arrival: false)
    elsewhere = create(:location, story: @story)
    gone_with_the_room = create(:playthrough_checkpoint, playthrough: @game, location: elsewhere)

    elsewhere.destroy!
    assert_not Playthrough::Checkpoint.exists?(gone_with_the_room.id)

    on_scene.update!(scene: create(:scene, story: @story, location: @room))
    on_scene.scene.destroy!
    assert_equal [ kept ], @game.checkpoints.reload.to_a

    @game.destroy!
    assert_empty Playthrough::Checkpoint.where(playthrough_id: @game.id)
  end
end
