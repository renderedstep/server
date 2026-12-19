require "test_helper"

# Somebody in another room shouting to the player to come back, staged with
# nothing played: from the next room the narrator is told it after the typed
# line; from too far it is told nothing; and an act in the player's own room
# is told as the seen corpus tells it, byte for byte.
class Eval::Prompt::ShoutStageTest < ActiveSupport::TestCase
  THEN = "The player types: turn a page of the daybook\n\n" \
         "Then, recorded by the game, and to be told after the player's act: ".freeze

  test "a shout from the next room is told after the player's act" do
    row = captured.fetch("heard")
    fact = row.dig("facts", "shout", "fact")
    who = row.dig("facts", "shout", "who")
    from = row.dig("facts", "shout", "from")
    assert_match(/\A#{Regexp.escape(who)} shouted from #{Regexp.escape(from)} to .+ in Ward Office 12 to come back\. Nobody moved\.\z/, fact)
    assert_includes prompt(row), "#{THEN}#{fact}\n"
    refute_match(/^Also here: .*#{Regexp.escape(who)}/, prompt(row))
    assert_equal [ fact ], row.dig("facts", "acts")
  end

  test "a shout from too far is not told" do
    row = captured.fetch("far")
    refute row.dig("facts", "shout", "heard")
    refute_includes prompt(row), "shouted"
    refute_includes prompt(row), "Then, recorded by the game"
  end

  test "an act in the player's own room is told as the seen corpus tells it" do
    row = captured.fetch("same_room")
    assert_includes prompt(row), "#{THEN}#{row.dig("facts", "shout", "fact")}\n"
    assert_equal Eval::Prompt::Seen.capture.fetch("leave").fetch("request"), row.fetch("request")
  end

  test "the digest names the corpus and the request" do
    shared = Eval::Prompt::RequestVersion.offline(Eval::Prompt.corpus("shout"))
    assert_equal Eval::Prompt::Shout.identity, shared.fetch(:request_identity)
  end

  test "the corpus validates" do
    assert_empty Eval::Prompt.corpus("shout").problems
  end

  private

  def captured = @captured ||= Eval::Prompt::Shout.capture
  def prompt(row) = row.dig("request", :user) || row.dig("request", "user")
end
