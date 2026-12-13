require "test_helper"

# `Playthrough::Checkpoint::Restore` puts a game back at an arrival: the rows a
# turn updates in place made what they were, the rows it appended since cut
# back, the clockwork wound back, the game pointed back -- and every turn
# played since left standing as a dead branch. These pin each part and each
# refusal on hand-made rows; the walk that plays it on the engine is
# `EngineSweepRestoreTest`.
class Playthrough::Checkpoint::RestoreTest < ActiveSupport::TestCase
  setup do
    @story = create(:story)
    @yard = create(:location, story: @story, name: "The Yard")
    @house = create(:location, story: @story, name: "The Counting House")
    @arrival = create(:scene, story: @story, location: @house, story_timestamp: @story.start_time + 1.hour)
    @game = create(:playthrough, story: @story, character: create(:character, :protagonist, story: @story),
                                 current_location: @house, current_scene: @arrival)
    @vitals = Playthrough::Vitals.instantiate!(@game, @game.character)
    @vitals.update!(hp_current: 7)
    @maren = create(:character, story: @story, location: @yard)
    @standing = create(:playthrough_npc_state, playthrough: @game, character: @maren, location: @yard)
    @ledger = create(:item, playthrough: @game, location: @house, character: nil, name: "ledger")
    @house.mark_protagonist_visit!(@arrival.story_timestamp)
    @checkpoint = Playthrough::Checkpoint.take!(@game)
  end

  # What a game played on to after the arrival: a turn in the yard, the
  # ledger taken, a blow, Maren following, hit points lost, a new room.
  def play_on!
    later = create(:scene, story: @story, location: @yard, previous_scene: @arrival,
                           story_timestamp: @arrival.story_timestamp + 10.minutes)
    @game.update!(current_scene: later, current_location: @yard)
    @ledger.update!(location: nil, character: @game.character)
    @vitals.update!(hp_current: 3)
    @standing.update!(following: true)
    @blow = create(:playthrough_blow, playthrough: @game)
    @coin = create(:item, playthrough: @game, location: @yard, character: nil, name: "coin")
    @yard.mark_protagonist_visit!(later.story_timestamp)
    later
  end

  test "the rows a turn changes are made what they were at the arrival" do
    play_on!

    @checkpoint.restore!

    assert_equal 7, @vitals.reload.hp_current
    assert_not @standing.reload.following
    assert_equal [ @house, nil ], [ @ledger.reload.location, @ledger.character ]
    assert_not Item.exists?(@coin.id), "a copy made after the arrival is gone"
    assert_not Playthrough::Blow.exists?(@blow.id), "a blow struck after the arrival is gone"
  end

  test "a row deleted since comes back with its own id" do
    play_on!
    @standing.destroy!
    @ledger.destroy!

    @checkpoint.restore!

    assert_equal @maren, Playthrough::NpcState.find(@standing.id).character
    assert_equal "ledger", Item.find(@ledger.id).name
  end

  test "the game is pointed back, and the turns since stay as a dead branch" do
    later = play_on!
    verdict = create(:playthrough_feedback, playthrough: @game, scene: later)
    submission = create(:playthrough_command, playthrough: @game, status: "completed", result_scene: later)

    game = @checkpoint.restore!

    assert_equal [ @house, @arrival ], [ game.current_location, game.current_scene ]
    assert_not_includes game.scene_chain, later
    # Nothing the owner judged or typed is lost: the branch is reachable by id.
    assert Scene.exists?(later.id)
    assert_equal later, verdict.reload.scene
    assert_equal later, submission.reload.result_scene
  end

  test "the clockwork is wound back, and a room first visited since was never visited" do
    play_on!
    mechanic = create(:world_mechanic, story: @story, last_run_at: @story.start_time + 3.hours)
    born = create(:location, story: @story, last_protagonist_visit: @story.start_time + 2.hours)
    house_visit = @house.reload.last_protagonist_visit

    @checkpoint.restore!

    assert_equal house_visit, @house.reload.last_protagonist_visit
    assert_nil @yard.reload.last_protagonist_visit
    assert_nil born.reload.last_protagonist_visit
    # A mechanic added since is not the checkpoint's to wind.
    assert_equal @story.start_time + 3.hours, mechanic.reload.last_run_at
  end

  test "this game's history written since is cut back, and the world's own is not" do
    play_on!
    mine = create(:world_event, :a_failed_quest, story: @story, playthrough: @game)
    mine.locations << @yard
    theirs = create(:world_event, :scheduled, story: @story)

    @checkpoint.restore!

    assert_not WorldEvent.exists?(mine.id)
    assert WorldEvent.exists?(theirs.id)
  end

  test "an ended game is put back to before its end" do
    play_on!
    @game.update!(ended_at: @story.start_time + 4.hours)

    assert_nil @checkpoint.restore!.ended_at
  end

  test "every later checkpoint falls onto the dead branch, and is not offered again" do
    play_on!
    later = Playthrough::Checkpoint.take!(@game)

    @checkpoint.restore!

    assert_predicate later.reload, :abandoned?
    assert_equal [ @checkpoint ], @game.checkpoints.live.to_a
    error = assert_raises(Playthrough::Checkpoint::Restore::Refused) { later.restore! }
    assert_equal :abandoned, error.reason
    # Its own checkpoint is still the game's to go back to, again.
    assert_equal @arrival, @checkpoint.restore!.current_scene
  end

  test "a turn in hand, another game's checkpoint and an unreadable one are refused, having written nothing" do
    play_on!
    other = Playthrough::Checkpoint.take!(create(:playthrough, story: @story, character: @game.character,
                                                               current_location: @yard))
    unreadable = Playthrough::Checkpoint.take!(@game)
    unreadable.update_columns(payload: unreadable.payload.merge("version" => 0))

    refusals = {}
    refusals[:another_game] = Playthrough::Checkpoint::Restore.new(@game, other)
    refusals[:unreadable] = Playthrough::Checkpoint::Restore.new(@game, unreadable)
    refusals.each do |reason, restore|
      error = assert_raises(Playthrough::Checkpoint::Restore::Refused) { restore.restore! }
      assert_equal reason, error.reason
    end

    create(:playthrough_command, playthrough: @game, status: "pending")
    error = assert_raises(Playthrough::Checkpoint::Restore::Refused) { @checkpoint.restore! }
    assert_equal :turn_in_hand, error.reason
    assert_equal Playthrough::Checkpoint::Restore::REFUSALS.fetch(:turn_in_hand), error.message

    assert_equal [ @yard, 3 ], [ @game.reload.current_location, @vitals.reload.hp_current ]
  end

  test "the session's door finds the checkpoint and lists the live ones, newest first" do
    play_on!
    later = Playthrough::Checkpoint.take!(@game)
    session = Playthrough::Session.new(@game)

    assert_equal [ later, @checkpoint ], session.checkpoints.to_a
    session.restore!(@checkpoint.id)
    assert_equal [ @checkpoint ], session.checkpoints.to_a
    assert_raises(ActiveRecord::RecordNotFound) { session.restore!(0) }
  end

  test "from here is the room's own arrival and from the door the one before it" do
    play_on!
    yard = Playthrough::Checkpoint.take!(@game)

    assert_equal [ yard, @checkpoint ], Playthrough::Checkpoint.here_and_door(@game, Time.current)
    assert_equal [ @checkpoint, nil ], Playthrough::Checkpoint.here_and_door(@game, @checkpoint.created_at)
  end
end
