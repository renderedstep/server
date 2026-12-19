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

  # Who walks in after the party, told once.
  WALKED_IN = "#{AFTER}Tobin Reyes walked out of Market to Counting House and is no longer in Market.\n".freeze
  NOTHING_CHANGED = "it with what is here now. Nothing the player saw has changed.\n"

  test "somebody who walked in behind the party is told after the arrival, and only there" do
    prompt, facts = staged("follow")
    assert_includes prompt, WALKED_IN
    assert_includes prompt, EXCEPTION
    assert_operator prompt.index("## As You Come In").to_i, :<=, prompt.index("## After You Come In")
    assert_told_once prompt
    refute_includes prompt, "## Since You Were Last Here"
    assert_equal "Tobin Reyes", facts.fetch("follower")
    assert_includes facts.fetch("present"), "Tobin Reyes"
    assert_nil facts.fetch("stayed_behind")
    assert_empty facts.fetch("unseen")
  end

  # The playtest's ladder: a person the player left in a room follows them
  # back into it. Neither gone, nor already here, nor a change.
  test "somebody the player left here who follows them back in is told only walking in" do
    prompt, facts = staged("follow_back")
    assert_includes prompt, WALKED_IN
    assert_told_once prompt
    assert_includes prompt, NOTHING_CHANGED
    assert_equal "Tobin Reyes", facts.fetch("follower")
    assert facts.fetch("returning")
  end

  test "somebody who follows the player back into a room they never stood in is not a change" do
    prompt, = staged("follow_new")
    assert_includes prompt, WALKED_IN
    assert_told_once prompt
    assert_includes prompt, NOTHING_CHANGED
  end

  test "somebody the player left here who stays behind is told no longer here, with nobody walking in" do
    prompt, facts = staged("stay_behind")
    assert_includes prompt, "in the order given.\n- Tobin Reyes is no longer here.\n"
    refute_includes prompt, "## After You Come In"
    refute_includes prompt, "The one exception"
    refute_includes prompt, "Tobin Reyes (Tobin)"
    assert_nil facts.fetch("follower")
    assert_equal "Tobin Reyes", facts.fetch("stayed_behind")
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
    assert read.call("Water laps at the stair. Tobin is gone. Tobin comes in behind you.", follow)["follower_told_gone"]
    assert read.call("Water laps at the stair. Maren waits. Tobin comes in behind you.", follow)["follower_told_gone"] == false
    stayed = { "stayed_behind" => "Tobin Reyes" }
    assert read.call("Water laps at the stair. Maren waits. Iri looks round.", stayed)["stayed_behind_missing"]
    assert read.call("Water laps at the stair. Maren waits. Tobin is no longer here.", stayed)["stayed_behind_missing"] == false
    assert_nil read.call("Water laps at the stair. Maren looks up. Iri waits.", {})["follower_told_gone"]
  end

  private

  # Tobin is named once, in the line telling him walking in: not among the
  # people here, nor in the records on the way in, nor as a change.
  def assert_told_once(prompt)
    room = prompt[prompt.index("## Who Is Here")..]
    assert_equal 1, room.scan("Tobin").size, prompt
    refute_includes prompt, "Tobin Reyes (Tobin)"
    assert_includes prompt, "Also here: Maren Vosk. Nobody else is alive here."
  end

  def staged(id)
    kase = Eval::Arrival::Seen.cases.find { |candidate| candidate.fetch("id") == id }
    Eval::Arrival::Seen::Stage.open(kase) { |stage| [ stage.request.fetch("user"), stage.facts ] }
  end

  def base = { "moved" => true, "returning" => false, "required" => [], "places" => {}, "room" => "Counting House",
               "protagonist" => [ "Iri Calder", "Iri" ] }
end
