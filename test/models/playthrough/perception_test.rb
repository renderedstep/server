require "test_helper"

# Host persistence only: exact geometry and actions remain engine tests.
class Playthrough::PerceptionTest < ActiveSupport::TestCase
  setup do
    @story = WorldSeed::Loader.load_file(Rails.root.join("test/fixtures/files/perception/world.yml"))
    @room = @story.opening_location
    @game = create(:playthrough, story: @story, character: @story.protagonist,
                                current_location: @room, current_scene: @story.opening_scene)
  end

  test "only a new game reads the opt-in and opening stance" do
    assert_equal "walls_v1", @game.perception_profile
    assert_equal @story.starting_stance, @game.perception_state.fetch("player")
    before = @game.perception_state.deep_dup
    @story.update!(perception_profile: nil, starting_stance: nil)
    legacy = create(:playthrough, story: @story, current_location: @room)
    @story.update!(perception_profile: "walls_v1")
    assert_nil legacy.reload.perception_profile
    assert_nil legacy.perception_state
    assert_equal before, @game.reload.perception_state
    unknown = create(:playthrough, story: @story, current_location: @room)
    assert_nil unknown.perception_state.fetch("player")
  end

  test "all narrator requests use the current view without leaking the hidden item" do
    before = Playthrough::Requests.narration(@game, command: "look")
    assert_includes before.to_json, "red coin"
    assert_not_includes before.to_json, "green bag"
    @game.items.find_by!(name: "green bag").update!(name: "hidden renamed bag", description: "A hidden change.")
    assert_equal before, Playthrough::Requests.narration(@game.reload, command: "look")
  end

  test "checkpoint restore keeps raw viewpoint bytes and observations" do
    raw = -> { Playthrough.connection.select_value("SELECT perception_state FROM playthroughs WHERE id = #{@game.id}") }
    before = raw.call
    checkpoint = Playthrough::Checkpoint.take!(@game, arrival: true)
    altered = @game.perception_state.deep_dup
    altered["player"]["heading"] = "east"
    altered["observations"] = []
    @game.update_columns(perception_state: altered)
    assert_not_equal before, raw.call
    checkpoint.restore!
    assert_equal before, raw.call
    assert_equal "walls_v1", @game.reload.perception_profile
  end

  test "a partial legacy checkpoint cannot erase a recorded viewpoint" do
    checkpoint = Playthrough::Checkpoint.take!(@game, arrival: true)
    payload = checkpoint.payload.deep_dup
    payload["playthrough"].except!("perception_profile", "perception_state")
    checkpoint.update!(payload: payload)
    before = @game.attributes
    error = assert_raises(Playthrough::Checkpoint::Restore::Refused) { checkpoint.restore! }
    assert_equal :unreadable, error.reason
    assert_equal before, @game.reload.attributes
  end

  test "legacy checkpoints retain their original column shape" do
    @story.update!(perception_profile: nil, starting_stance: nil)
    legacy = create(:playthrough, story: @story, current_location: @room)
    checkpoint = Playthrough::Checkpoint.take!(legacy, arrival: true)
    assert_equal %w[current_location_id current_scene_id ended_at], checkpoint.stood.keys
    assert_nil checkpoint.restore!.perception_state
  end

  test "perception effects block later commands after a failure" do
    %w[perception_move perception_entry].each do |step|
      command = create(:playthrough_command, playthrough: @game, status: "failed",
                         journal: { "version" => 1, "steps" => { step => { "done" => true } } })
      assert command.blocks_later?, step
      command.destroy!
    end
  end

  test "the opted-in map draws exactly the engine aperture while legacy stays unchanged" do
    map = Story::Map.new(@story, playthrough: @game)
    back = @story.locations.find_by!(name: "The Back Room")
    a = map.send(:build_room, @room, 0, 0)
    b = map.send(:build_room, back, 0, 0)
    door = map.send(:doorways_among, [ a, b ]).sole
    portal = Playthrough::Requests.build(:perception_portals, location: @room.id).sole
    expected = portal.fetch("opening_local_doubled").flatten.map { |n| n * Story::Map::PACE / 2.0 }
    assert_equal expected, [ door.x1, door.y1, door.x2, door.y2 ]
    legacy = Story::Map.doorway_between(a, b)
    assert_equal 2 * Story::Map::PACE, (legacy.x2 - legacy.x1).abs + (legacy.y2 - legacy.y1).abs
    assert_equal Story::Map::PACE, (door.x2 - door.x1).abs + (door.y2 - door.y1).abs
  end

  test "doctor and rollout report invalid state without repairing it" do
    @game.update_columns(perception_state: { version: 999 })
    before = @game.attributes
    finding = Story::Doctor.new(@story).findings.find { |f| f.code == :invalid_perception_state }
    assert finding.fatal?
    assert_equal :manual, finding.remedy
    assert_includes Update::REGISTRY, Update::Steps::RoomPerception
    assert_not Update::Steps::RoomPerception.model_calls?
    [ false, true ].each do |dry_run|
      report = Update::Steps::RoomPerception.new(dry_run: dry_run).call
      assert_not report.changed?
      assert report.lines.any? { |line| line.include?("invalid_perception_state") }
      assert_equal before, @game.reload.attributes
    end
  end
end
