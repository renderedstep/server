require "test_helper"

# THE KEPT VOLITION BASELINE, RE-SCORED FOR FREE FROM ITS OWN FILES.
#
# `rake eval:volition_baseline_summary` prints what this reads. The figures
# pinned here are the ones the set's README reports, so a change to the
# summary that would move a reported number fails here first.
#
# `SET` was bought again when the act question began offering a shout to
# whoever the player has just left (two of the twelve rooms). `BEFORE`, the
# set it replaces, is kept as it was measured, on the rooms without the shout.
class Eval::VolitionBaselineTest < ActiveSupport::TestCase
  SET = "volition-baseline-20261218".freeze
  BEFORE = "volition-baseline-20260926".freeze
  SHOUTING = %w[hallway-grenn-alone tidepost-neb-alone].freeze

  setup { @summary = Eval::VolitionProbe::Baseline.summary(SET) }

  test "every call answered and none failed" do
    assert_equal 48, @summary["calls"]
    assert_equal 48, @summary["succeeded"]
    assert_empty @summary["failed"]
  end

  test "the set was measured on the staged rooms the fixture pins today" do
    kept = JSON.parse(Eval::VolitionProbe::ROOT.join(SET, "receipts.json").read)

    assert_equal "openrouter_decisions", kept["transport"]
    assert_equal Digest::SHA256.file(Eval::VolitionProbe::ROOT.join(SET, "requests.json")).hexdigest, kept["requests_sha256"]
    assert_equal Eval::VolitionProbe::ROOMS.read, Eval::VolitionProbe::ROOT.join(SET, "requests.json").read
  end

  test "the headline figures recompute" do
    assert_equal 56, @summary["answers"]
    assert_equal 47, @summary["pressure_crossed"]
    assert_equal({ "give" => 3, "move" => 8, "take" => 8, "wait" => 37 }, @summary["shapes_chosen"])
    assert_in_delta 0.00169512, @summary["receipt_total"], 1e-12
  end

  test "a shout is offered only where the player stands in the next room, and nobody took it" do
    requests = JSON.parse(Eval::VolitionProbe::ROOT.join(SET, "requests.json").read)
    offering = requests.select do |room|
      room["questions"].any? { |key, q| key.end_with?(":act") && q["criteria"].values.any? { |s| s.start_with?("Shout to") } }
    end
    assert_equal SHOUTING, offering.map { |room| room["room"] }

    assert_not_includes @summary["shapes_chosen"].keys, "shout"
  end

  test "every chosen act is one the room offered" do
    @summary["people"].flat_map { |p| p["reps"] }.each { |rep| assert rep["sentence"], rep.inspect }
  end

  test "the set before still recomputes as it was measured" do
    before = Eval::VolitionProbe::Baseline.summary(BEFORE)

    assert_equal 48, before["succeeded"]
    assert_equal 48, before["pressure_crossed"]
    assert_equal({ "give" => 2, "move" => 8, "take" => 8, "wait" => 38 }, before["shapes_chosen"])
    assert_in_delta 0.001683864, before["receipt_total"], 1e-12
  end

  test "a shape is read off each of the offered sentences" do
    assert_equal "wait", Eval::VolitionProbe::Baseline.shape_of("Stay where you are and change nothing.")
    assert_equal "stop_following", Eval::VolitionProbe::Baseline.shape_of("Stay in The Supply Closet when the player leaves.")
    assert_equal "follow", Eval::VolitionProbe::Baseline.shape_of("Accompany Odile Vance when they leave this room.")
    assert_equal "shout", Eval::VolitionProbe::Baseline.shape_of("Shout to Isbet Marrow in Grenn's Boarding House, Room 3 to come back.")
  end
end
