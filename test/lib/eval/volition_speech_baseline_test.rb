require "test_helper"

# THE KEPT VOLITION BASELINE WITH THE SPEECH QUESTION, RE-SCORED FOR FREE.
#
# `rake eval:volition_baseline_summary SET=volition-speech-baseline-20261218`
# prints what this reads. The figures pinned here are the ones the set's
# README reports, so a change to the summary that would move a reported
# number fails here first.
#
# `SET` was bought again when the act question began offering a shout to
# whoever the player has just left (two of the twelve rooms). `THEN` is the
# set it replaces, kept as it was measured, and what it showed beside the
# set without the speech question (`WITHOUT`) is held here as it was found.
class Eval::VolitionSpeechBaselineTest < ActiveSupport::TestCase
  SET = "volition-speech-baseline-20261218".freeze
  THEN = "volition-speech-baseline-20261004".freeze
  WITHOUT = "volition-baseline-20260926".freeze

  setup { @summary = Eval::VolitionProbe::Baseline.summary(SET) }

  test "every call answered and none failed" do
    assert_equal 48, @summary["calls"]
    assert_equal 48, @summary["succeeded"]
    assert_empty @summary["failed"]
  end

  test "the set was measured on the speech rooms the fixture pins today" do
    kept = JSON.parse(Eval::VolitionProbe::ROOT.join(SET, "receipts.json").read)

    assert_equal "openrouter_decisions", kept["transport"]
    assert_equal Digest::SHA256.file(Eval::VolitionProbe::ROOT.join(SET, "requests.json")).hexdigest, kept["requests_sha256"]
    assert_equal Eval::VolitionProbe::SPEECH_ROOMS.read, Eval::VolitionProbe::ROOT.join(SET, "requests.json").read
  end

  test "the headline figures recompute" do
    assert_equal 56, @summary["answers"]
    assert_equal 48, @summary["pressure_crossed"]
    assert_equal({ "give" => 2, "move" => 8, "take" => 8, "wait" => 38 }, @summary["shapes_chosen"])
    assert_equal 48, @summary["speech_answers"]
    assert_equal({ "greet" => 12, "silent" => 36 }, @summary["speech_chosen"])
    assert_in_delta 0.001865472, @summary["receipt_total"], 1e-12
  end

  test "with a shout on offer, every person's acts, serves and words are what they were before it" do
    before = Eval::VolitionProbe::Baseline.summary(THEN)["people"]
    before.zip(@summary["people"]).each do |was, now|
      assert_equal [ was["room"], was["name"] ], [ now["room"], now["name"] ]
      assert_equal was["reps"].map { |rep| rep["act"] }.tally, now["reps"].map { |rep| rep["act"] }.tally, now["name"]
      assert_equal was["reps"].map { |rep| rep["serves"] }, now["reps"].map { |rep| rep["serves"] }, now["name"]
      assert_equal was["reps"].map { |rep| rep["speech_shape"] }, now["reps"].map { |rep| rep["speech_shape"] }, now["name"]
    end
  end

  test "the set before still shows the speech question moved no act, as it was measured" do
    without = Eval::VolitionProbe::Baseline.summary(WITHOUT)["people"]
    with = Eval::VolitionProbe::Baseline.summary(THEN)
    assert_in_delta 0.001854216, with["receipt_total"], 1e-12
    without.zip(with["people"]).each do |was, now|
      assert_equal [ was["room"], was["name"] ], [ now["room"], now["name"] ]
      assert_equal was["reps"].map { |rep| rep["act"] }.tally, now["reps"].map { |rep| rep["act"] }.tally, now["name"]
      assert_equal was["reps"].map { |rep| rep["serves"] }, now["reps"].map { |rep| rep["serves"] }, now["name"]
      assert_in_delta was["pressure_mean"], now["pressure_mean"], 0.01 + 1e-9, now["name"]
    end
  end

  test "every speech answer is one the room offered" do
    @summary["people"].flat_map { |p| p["reps"] }.select { |rep| rep["speech"] }.each do |rep|
      assert rep["speech_option"], rep.inspect
    end
  end
end
