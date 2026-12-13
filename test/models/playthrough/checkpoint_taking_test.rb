require "test_helper"

# WHEN A `Playthrough::Checkpoint` IS TAKEN, on the engine that plays every
# turn: as a game opens, and after a line that left the party in another room.
# A look moves nobody and takes nothing. Played on a scratch copy, because the
# engine writes on a connection of its own (`PlaysOnRust`); no model is asked.
class Playthrough::CheckpointTakingTest < ActiveSupport::TestCase
  include PlaysOnRust

  ARRIVAL = {
    "description" => "The counting house opens before you.",
    "summary" => "The player walks into the counting house."
  }.freeze

  setup do
    @game = create(:playthrough, :started)
    @hall = @game.current_location
    @house = create(:location, story: @game.story, name: "Counting House")
    [ [ @hall, @house ], [ @house, @hall ] ].each do |from, to|
      create(:location_connection, location: from, connected_location: to, distance: "adjacent", travel_method: "walking")
    end
  end

  test "a game opens on its first checkpoint" do
    story = @game.story
    create(:scene, :opening, story: story, location: @hall)

    game = Playthrough::Session.begin!(story).playthrough

    assert_equal [ @hall ], game.checkpoints.map(&:location)
    assert_equal game.current_scene, game.checkpoints.sole.scene
  end

  test "a line that walks into another room takes a checkpoint, and a look does not" do
    session = Playthrough::Session.new(@game)

    replying(reply(:arrival, ARRIVAL)) { session.play("/move Counting House", request_token: "in") }
    arrival = @game.checkpoints.sole
    assert_equal @house, arrival.location
    assert_equal @game.reload.current_scene, arrival.scene

    assert_no_difference -> { @game.checkpoints.count } do
      replying(reply(:classifier, NOT_A_MOVE), reply(:narration, "The ledgers lie open.")) do
        session.play("look around", request_token: "look")
      end
    end
    # The look was played: it wrote a turn of its own, in the same room.
    assert_not_equal arrival.scene, @game.reload.current_scene
    assert_equal @house, @game.current_scene.location
    assert_no_difference -> { @game.checkpoints.count } do
      # The same line delivered again finishes without being played again.
      replying { session.play("/move Counting House", request_token: "in") }
    end
  end

  test "an offline walk takes one at every door, back the way it came too" do
    Playthrough::RustEngine.play(@game, "/go counting house")
    Playthrough::RustEngine.play(@game, "/look")
    Playthrough::RustEngine.play(@game, "/go #{@hall.name}")

    assert_equal [ @house, @hall ], @game.checkpoints.order(:id).map(&:location)
  end
end
