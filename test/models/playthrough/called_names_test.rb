require "test_helper"

# "SAY HELLO TO YOUR MOTHER", PLAYED. The owner, playing Ida Marsh, typed it in
# a room with her mother Annis and was refused: "That did not resolve to
# anybody who is here. Here with you: Annis Marsh." A person now also answers
# to what the player calls them (`characters.called`), and the engine resolves
# the classifier's answer against those names with the "your" taken off
# (renderedstep/engine#109). These play the line through the session on the
# Rust engine, the classifier's answer replayed as the owner's model gave it.
class Playthrough::CalledNamesTest < ActiveSupport::TestCase
  include PlaysOnRust

  SAID = "Annis looks up from the bread. \"There you are.\"".freeze

  setup do
    story = create(:story)
    kitchen = create(:location, story: story, name: "The Marsh Kitchen")
    create(:character, :protagonist, story: story, fullname: "Ida Marsh", nickname: "Ida")
    @annis = create(:character, story: story, fullname: "Annis Marsh", nickname: "Annis", called: [ "mother" ],
                                location: kitchen)
    @session = Playthrough::Session.new(Playthrough::Session.begin!(story).playthrough)
  end

  test "a line naming her as the player calls her is Annis, and the classifier is shown the name" do
    talked = EngineSweep.without_a_model do
      replying(reply(:classifier, { "intent" => "talk", "target" => "your mother", "also_named" => "nothing" },
                     includes: [ "- Annis Marsh (Annis, mother)" ]),
               reply(:character, { "pre_thought" => "Ida.", "pre_feeling" => "glad", "action" => SAID,
                                   "post_thought" => "She looks tired.", "post_feeling" => "warm",
                                   "inner_resolution" => "Feed her first.", "engine_action" => "none" }),
               reply(:"interaction-narration", "Your mother looks up from the bread and smiles.")) do
        @session.play("Say hello to your mother")
      end
    end

    assert_equal @annis, Playthrough::Paragraph.replies(talked).sole.character
  end

  test "a name nobody here is called is refused as it always was" do
    @annis.update!(called: [])

    refused = EngineSweep.without_a_model do
      replying(reply(:classifier, { "intent" => "talk", "target" => "your mother", "also_named" => "nothing" })) do
        @session.play("Say hello to your mother")
      end
    end

    assert_match "That did not resolve to anybody who is here. Here with you: Annis Marsh.", refused.text
  end
end
