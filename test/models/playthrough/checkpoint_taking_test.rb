require "test_helper"

# WHEN A `Playthrough::Checkpoint` IS TAKEN, on the engine that plays every
# turn: as a game opens, and after every turn, an arrival marked as one. A
# redelivered line plays nothing and takes nothing. Played on a scratch copy, because the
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
    assert_predicate game.checkpoints.sole, :arrival?
  end

  test "a move and a look each take one, the move as an arrival, and a redelivered line takes none" do
    session = Playthrough::Session.new(@game)

    replying(reply(:arrival, ARRIVAL)) { session.play("/move Counting House", request_token: "in") }
    arrival = @game.checkpoints.sole
    assert_equal [ @house, @game.reload.current_scene, true ], [ arrival.location, arrival.scene, arrival.arrival? ]
    assert_equal "arrived in Counting House", arrival.label

    replying(reply(:classifier, NOT_A_MOVE), reply(:narration, "The ledgers lie open.")) do
      session.play("look around", request_token: "look")
    end
    look = @game.checkpoints.order(:id).last
    assert_not_equal arrival, look
    assert_equal [ @house, @game.reload.current_scene, false ], [ look.location, look.scene, look.arrival? ]
    assert_equal "look around", look.label

    assert_no_difference -> { @game.checkpoints.count } do
      # The same line delivered again finishes without being played again.
      replying { session.play("/move Counting House", request_token: "in") }
    end
  end

  test "an offline walk takes one after every turn: a look, a take and a move" do
    create(:item, playthrough: @game, location: @hall, character: nil, name: "ledger")

    Playthrough::RustEngine.play(@game, "/look")
    Playthrough::RustEngine.play(@game, "take the ledger")
    Playthrough::RustEngine.play(@game, "/go counting house")
    Playthrough::RustEngine.play(@game, "/go #{@hall.name}")

    taken = @game.checkpoints.order(:id).to_a
    assert_equal [ @hall, @hall, @house, @hall ], taken.map(&:location)
    assert_equal [ false, false, true, true ], taken.map(&:arrival?)
    # A line played with no model writes no scene, so nothing says what was
    # typed; the browser's turns do (the test above).
    assert_equal [ "a turn in #{@hall.name}", "a turn in #{@hall.name}", "arrived in Counting House", "arrived in #{@hall.name}" ],
                 taken.map(&:label)
    # The take is kept as the game stood after it: the ledger off the floor.
    ledger_on = ->(checkpoint) { checkpoint.rows("items").find { |row| row["name"] == "ledger" }.fetch("location_id") }
    assert_equal [ @hall.id, nil ], taken.first(2).map(&ledger_on)

    # A line the engine refused played no turn, and takes nothing.
    assert_no_difference -> { @game.checkpoints.count } do
      Playthrough::RustEngine.play(@game, "take the moon")
    end
  end
end
