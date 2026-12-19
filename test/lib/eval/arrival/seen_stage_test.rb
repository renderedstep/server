require "test_helper"

# What the others did on the turn the party walked in, staged with nothing
# played: whoever walked in after the party is told after the arrival, and
# what was done in the room left behind is told nowhere.
class Eval::Arrival::SeenStageTest < ActiveSupport::TestCase
  AFTER = "## After You Come In\nRecorded by the game. Narrate each after your arrival, in the order given, " \
          "and name each in the summary too: whoever walked in comes in after you.\n"
  # The rule on who is here names the block as its one exception, only
  # where the block is sent.
  EXCEPTION = "arriving. Do not add a person who is not on that list. The one exception\n  " \
              "is \"After You Come In\" below: tell each line of it as it says\n"

  test "somebody who walked in behind the party is told after the arrival" do
    prompt, facts = staged("follow")
    assert_includes prompt, "#{AFTER}Tobin Reyes walked out of Market to Counting House and is no longer in Market.\n"
    assert_includes prompt, EXCEPTION
    assert_operator prompt.index("## As You Come In").to_i, :<=, prompt.index("## After You Come In")
    assert_equal "Tobin Reyes", facts.fetch("follower")
    assert_includes facts.fetch("present"), "Tobin Reyes"
    assert_empty facts.fetch("unseen")
  end

  test "what was done in the room left behind is not in the arrival" do
    prompt, facts = staged("unseen")
    refute_includes prompt, "## After You Come In"
    refute_includes prompt, "The one exception"
    refute_includes prompt, "lantern"
    refute_includes prompt, "Tobin"
    assert_nil facts.fetch("follower")
    assert_equal [ "tin lantern" ], facts.fetch("unseen")
  end

  test "every case stages the same request twice" do
    Eval::Arrival::Seen.cases.each do |kase|
      assert_equal(*2.times.map { Eval::Arrival::Seen::Stage.open(kase) { |stage| stage.request } })
    end
  end

  test "the readings find the follower and the unseen thing" do
    row = ->(text, facts) { { "description" => text, "summary" => "Iri walks in.", "facts" => base.merge(facts) } }
    follow = { "follower" => "Tobin Reyes" }
    read = ->(text, facts) { Eval::Arrival::Scorer.read(row.call(text, facts)).fetch("description") }
    assert read.call("Water laps at the stair. Maren waits. Tobin comes in behind you.", follow)["follow_missing"] == false
    assert read.call("Water laps at the stair. Maren waits. Tobin stands by the desk.", follow)["follow_missing"]
    assert read.call("Tobin waits by the desk. Water laps at the stair. Maren looks up.", follow)["follower_before_arrival"]
    assert read.call("Water laps at the stair. Maren looks up. The lantern swings.", "unseen" => [ "tin lantern" ])["unseen_told"]
    assert_nil read.call("Water laps at the stair. Maren looks up. Iri waits.", {})["unseen_told"]
    assert_nil read.call("Water laps at the stair. Maren looks up. Iri waits.", {})["follow_missing"]
  end

  private

  def staged(id)
    kase = Eval::Arrival::Seen.cases.find { |candidate| candidate.fetch("id") == id }
    Eval::Arrival::Seen::Stage.open(kase) { |stage| [ stage.request.fetch("user"), stage.facts ] }
  end

  def base = { "moved" => true, "returning" => false, "required" => [], "places" => {}, "room" => "Counting House",
               "protagonist" => [ "Iri Calder", "Iri" ] }
end
