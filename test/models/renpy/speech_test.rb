require "test_helper"

# The owner's follow-up of 2026-12-04: a spoken line is a record of who said it,
# so the Ren'Py script can show it as that character's and keep narration for
# the rest. `Renpy::Speech` finds a recorded line in the narrator's paragraph.
class Renpy::SpeechTest < ActiveSupport::TestCase
  setup do
    @story = create(:story)
    @wren = create(:character, story: @story, fullname: "Wren Halloway")
  end

  def pieces(paragraph, line) = Renpy::Speech.pieces(paragraph, { @wren => line }).map { |piece| [ piece.speaker&.fullname, piece.text ] }

  test "a recorded line is its speaker's and the sentences around it stay narration" do
    paragraph = %(Wren turns to you, her eyes wide. "Huh?" she says. Immediately she shuts her eyes.)

    assert_equal [ [ nil, "Wren turns to you, her eyes wide. " ], [ "Wren Halloway", "Huh?" ],
                   [ nil, " she says. Immediately she shuts her eyes." ] ],
                 pieces(paragraph, "Huh?")
  end

  test "a line the narrator split around a clause is the speaker's in both halves" do
    paragraph = %("Sit down," Wren says, pulling out a chair, "and tell me what you saw.")

    assert_equal [ "Wren Halloway", "Wren Halloway" ],
                 pieces(paragraph, "Sit down, and tell me what you saw.").filter_map(&:first)
  end

  test "curly quotes, case and punctuation do not change whose words they are" do
    assert_equal [ [ "Wren Halloway", "Huh" ] ],
                 pieces("“Huh”", "huh?").select(&:first)
  end

  test "a quotation nobody recorded stays narration" do
    paragraph = %(The sign reads "Closed for the winter." Wren shrugs.)

    assert_equal [ [ nil, paragraph ] ], pieces(paragraph, "Huh?")
  end

  test "with no recorded line the whole paragraph is narration" do
    assert_equal [ [ nil, %("Huh?" she says.) ] ], pieces(%("Huh?" she says.), "")
  end
end
