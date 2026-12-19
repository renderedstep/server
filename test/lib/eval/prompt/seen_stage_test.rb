require "test_helper"

# Somebody who walked out on the player's own turn, staged with nothing
# played: the narrator's request no longer has them here, and tells their
# leaving after the typed line.
class Eval::Prompt::SeenStageTest < ActiveSupport::TestCase
  test "somebody who walked out is told after the player's act and is no longer here" do
    captured = Eval::Prompt::Seen.capture
    assert_equal [ "leave" ], captured.keys
    row = captured.fetch("leave")
    prompt = row.dig("request", :user) || row.dig("request", "user")
    fact = row.dig("facts", "seen", "fact")
    assert_match(/\A#{Regexp.escape(row.dig("facts", "seen", "who"))} walked out of Ward Office 12 to /, fact)
    assert_includes prompt, "The player types: turn a page of the daybook\n\n" \
                            "Then, recorded by the game, and to be told after the player's act: #{fact}\n"
    refute_includes prompt, "Also on this turn"
    refute_match(/^Also here: .*#{Regexp.escape(row.dig("facts", "seen", "who"))}/, prompt)
    assert_equal [ fact ], row.dig("facts", "acts")
  end

  test "the digest names the corpus and the request" do
    shared = Eval::Prompt::RequestVersion.offline(Eval::Prompt.corpus("seen"))
    assert_equal Eval::Prompt::Seen.identity, shared.fetch(:request_identity)
  end

  test "the corpus validates" do
    assert_empty Eval::Prompt.corpus("seen").problems
  end
end
