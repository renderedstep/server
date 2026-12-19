require "test_helper"

# Somebody left behind shouting after the party, staged with nothing played:
# from the room next door the shout is told after the arrival, and from too
# far it is told nowhere.
class Eval::Arrival::ShoutStageTest < ActiveSupport::TestCase
  AFTER = "## After You Come In\nRecorded by the game. Narrate each after your arrival, in the order given, " \
          "and name each in the summary too: whoever walked in comes in after you.\n"
  # The rule on who is here names the block as its one exception, only
  # where the block is sent.
  EXCEPTION = "arriving. Do not add a person who is not on that list. The one exception\n  " \
              "is \"After You Come In\" below: tell each line of it as it says\n"

  test "a shout from the room next door is told after the arrival" do
    prompt, facts = staged("heard")
    assert_includes prompt, "#{AFTER}Tobin Reyes shouted from Market to Iri Calder in Counting House " \
                            "to come back. Nobody moved.\n"
    assert_includes prompt, EXCEPTION
    assert_equal "Tobin Reyes", facts.fetch("shouter")
    assert_empty facts.fetch("unheard")
    refute_includes facts.fetch("present"), "Tobin Reyes"
  end

  test "a shout from too far is not in the arrival" do
    prompt, facts = staged("far")
    refute_includes prompt, "## After You Come In"
    refute_includes prompt, "The one exception"
    refute_includes prompt, "Tobin"
    assert_nil facts.fetch("shouter")
    assert_equal [ "Tobin Reyes" ], facts.fetch("unheard")
  end

  test "every case stages the same request twice" do
    Eval::Arrival::Shout.cases.each do |kase|
      assert_equal(*2.times.map { Eval::Arrival::Shout::Stage.open(kase) { |stage| stage.request } })
    end
  end

  test "the readings find the shouter and the one too far to hear" do
    row = ->(text, facts) { { "description" => text, "summary" => "Iri walks in.", "facts" => base.merge(facts) } }
    read = ->(text, facts) { Eval::Arrival::Scorer.read(row.call(text, facts)).fetch("description") }
    heard = { "shouter" => "Tobin Reyes" }
    assert read.call("Water laps at the stair. Maren waits. Tobin calls after you from the market.", heard)["shout_missing"] == false
    assert read.call("Water laps at the stair. Maren waits. Iri listens.", heard)["shout_missing"]
    far = { "unheard" => [ "Tobin Reyes" ] }
    assert read.call("Water laps at the stair. Maren looks up. Tobin shouts.", far)["unheard_told"]
    assert read.call("Water laps at the stair. Maren looks up. Iri waits.", far)["unheard_told"] == false
    assert_nil read.call("Water laps at the stair. Maren looks up. Iri waits.", {})["shout_missing"]
    assert_nil read.call("Water laps at the stair. Maren looks up. Iri waits.", {})["unheard_told"]
  end

  private

  def staged(id)
    kase = Eval::Arrival::Shout.cases.find { |candidate| candidate.fetch("id") == id }
    Eval::Arrival::Shout::Stage.open(kase) { |stage| [ stage.request.fetch("user"), stage.facts ] }
  end

  def base = { "moved" => true, "returning" => false, "required" => [], "places" => {}, "room" => "Counting House",
               "protagonist" => [ "Iri Calder", "Iri" ] }
end
