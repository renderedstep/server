require "test_helper"

# THE STORY SO FAR, READ OFF A GAME PLAYED THROUGH THE SESSION: the opening and
# a conversation in the chapter hall, a walk to the gatehouse and back, every
# turn drafted by the engine's replay of a model, on a scratch copy of the
# database (`PlaysOnRust`) under `EngineSweep.without_a_model`. Then the
# owner acts on lines through the session, as the page does, and the reading
# is held to the plan's promise: every line, first by place and then by
# person, the owner's words beside each draft, and the places that still hold
# only drafts.
class Playthrough::StorySoFarTest < ActiveSupport::TestCase
  include PlaysOnRust

  WORLD = "lib/engine_sweep/worlds/a-bell-nobody-has-rung.yml".freeze
  SAID = "Oda leans on her broom. \"The bell? Ask the prior.\"".freeze
  NARRATED = "Oda leans on her broom and tells you to ask the prior about the bell.".freeze
  AT_THE_GATE = "The gatehouse is cold, its window barred.".freeze
  BACK_IN_THE_HALL = "You come back into the long hall.".freeze

  test "every line, by place in the order the game reached them, then by person" do
    EngineSweep.without_a_model do
      game, opening, talked, gate, back = play_a_while
      oda = Playthrough::Paragraph.replies(talked).sole.character
      story = Playthrough::StorySoFar.new(game)

      assert_equal [ "Chapter Hall", "Gatehouse" ], story.places.map(&:name)
      hall, gatehouse = story.places
      assert_equal [ nil, oda ], hall.voices.map(&:character), "the narrator first, then each person who spoke"
      assert_predicate hall.voices.first, :narrator?
      assert_equal [ opening, talked, back ], hall.voices.first.lines.map(&:scene), "a place revisited gathers its later lines"
      assert_equal [ [ talked, SAID ] ], hall.voices.last.lines.map { |line| [ line.scene, line.text ] }
      assert_equal [ [ gate, AT_THE_GATE ] ], gatehouse.lines.map { |line| [ line.scene, line.text ] }
      assert_equal [ opening.description, NARRATED, BACK_IN_THE_HALL ], hall.voices.first.lines.map(&:draft)

      assert_equal story.places, story.only_drafts, "nothing the owner has touched yet"
      assert story.lines.none?(&:owned?)
      assert_equal [ nil ], story.lines.map(&:revision).uniq
    end
  end

  test "the owner's words stand beside each draft, and a place with one of them no longer holds only drafts" do
    EngineSweep.without_a_model do
      game, opening, talked, gate, = play_a_while
      session = Playthrough::Session.new(game)
      oda = Playthrough::Paragraph.replies(talked).sole.character
      session.revise_paragraph!(opening, "edited", "You stand in the cold hall with Oda.")
      session.revise_line!(talked, oda, "rewritten", "\"Go and ask the prior.\"")

      story = Playthrough::StorySoFar.new(game)
      hall = story.places.first
      edited, = hall.voices.first.lines
      assert_equal [ "edited", "You stand in the cold hall with Oda.", opening.description ],
                   [ edited.revision, edited.text, edited.draft ]
      said = hall.voices.last.lines.sole
      assert_equal [ "rewritten", "\"Go and ask the prior.\"", SAID ], [ said.revision, said.text, said.draft ]
      assert_equal [ "Gatehouse" ], story.only_drafts.map(&:name)

      session.revise_paragraph!(gate, "kept")
      story = Playthrough::StorySoFar.new(game)
      assert_empty story.only_drafts
      kept = story.places.last.lines.sole
      assert_equal [ "kept", AT_THE_GATE ], [ kept.revision, kept.text ], "a kept draft is the owner's line in the draft's words"
    end
  end

  test "another game of the same story reads none of this game's rows" do
    EngineSweep.without_a_model do
      game, opening, = play_a_while
      Playthrough::Session.new(game).revise_paragraph!(opening, "rewritten", "Mine.")
      other = Playthrough::Session.begin!(game.story).playthrough

      story = Playthrough::StorySoFar.new(other)
      assert_equal [ opening ], story.lines.map(&:scene), "the opening is shared; the rows are not"
      assert_not story.lines.sole.owned?
    end
  end

  private

  # The opening in the chapter hall, a conversation with Oda there, a walk to
  # the gatehouse, and a walk back.
  def play_a_while
    game = Playthrough::Session.begin!(WorldSeed::Loader.load_file(Rails.root.join(WORLD))).playthrough
    session = Playthrough::Session.new(game)
    opening = game.current_scene
    talked = replying(reply(:character, { "pre_thought" => "A visitor.", "pre_feeling" => "patient", "action" => SAID,
                                          "post_thought" => "She will not let it lie.", "post_feeling" => "dry",
                                          "inner_resolution" => "I will finish the floor.", "engine_action" => "none" }),
                      reply(:"interaction-narration", NARRATED)) { session.play("/talk Oda") }
    gate = replying(reply(:arrival, { "description" => AT_THE_GATE, "summary" => "Ilse walks to the gatehouse." })) do
      session.play("/move Gatehouse")
    end
    back = replying(reply(:arrival, { "description" => BACK_IN_THE_HALL, "summary" => "Ilse walks back." })) do
      session.play("/move Chapter Hall")
    end
    [ game, opening, talked, gate, back ]
  end
end
