require "test_helper"

# THE APPROVED PROMPTS. test/fixtures/files/art/ holds, byte for byte, the
# prompts approved for The Lunar Cartographer's opening; the templates must
# still make exactly those. A failure here means the text a model reads has
# changed -- which needs a baseline and an approval, not a new fixture.
class Artwork::PromptTest < ActiveSupport::TestCase
  APPROVED = Rails.root.join("test/fixtures/files/art")

  setup do
    @story = WorldSeed::Loader.load_file(Rails.root.join("db/seeds/worlds/the-lunar-cartographer.yml"))
    @grenn = @story.characters.find_by!(fullname: "Grenn Ollivar")
    @isbet = @story.protagonist
    @room = @story.opening_scene.location
  end

  test "Grenn's standing portrait is the approved prompt" do
    assert_equal APPROVED.join("grenn-standing.txt").read, Artwork::Prompt.standing(@grenn)
  end

  test "Isbet's head and shoulders is the approved prompt" do
    assert_equal APPROVED.join("isbet-side.txt").read, Artwork::Prompt.side(@isbet)
  end

  test "the room's background, at the opening's hour, is the approved prompt" do
    assert_equal APPROVED.join("room-background.txt").read,
                 Artwork::Prompt.background(@room, at: @story.opening_scene.story_timestamp)
  end

  test "Grenn's second expression is the approved prompt" do
    assert_equal APPROVED.join("grenn-stern.txt").read, Artwork::Prompt.expression("stern")
  end

  test "the plan for the opening sends exactly the approved prompts" do
    prompts = Artwork::Plan.new(Renpy::Export.opening(@story)).pictures.map(&:prompt)

    assert_equal %w[grenn-standing isbet-side room-background grenn-stern].map { |name| APPROVED.join("#{name}.txt").read }, prompts
  end

  test "the time of day comes from the story clock by a fixed table" do
    at = ->(hour, minute = 0) { Artwork::Prompt.time_of_day(Time.utc(2026, 8, 31, hour, minute)) }

    assert_equal "night (11 p.m.)", at.call(23)
    assert_equal "night (12 a.m.)", at.call(0)
    assert_equal "night (4:30 a.m.)", at.call(4, 30)
    assert_equal "dawn (5 a.m.)", at.call(5)
    assert_equal "morning (11 a.m.)", at.call(11)
    assert_equal "afternoon (12 p.m.)", at.call(12)
    assert_equal "evening (7 p.m.)", at.call(19)
    assert_equal "night (8 p.m.)", at.call(20)
  end

  test "a line whose record is blank is left out rather than sent empty" do
    # Unsaved: a stored character and story require all three. The prompt does
    # not rely on that.
    person = build(:character, age: nil, appearance: "")
    person.story.genre = ""

    prompt = Artwork::Prompt.standing(person)

    assert_no_match(/Genre of the story/, prompt)
    assert_no_match(/Age:/, prompt)
    assert_no_match(/How this person looks/, prompt)
    assert_includes prompt, "Sex: #{person.sex_label}."
    assert_includes prompt, "What this person is wearing: #{Artwork::Prompt::ORDINARY_CLOTHES}"
  end
end
