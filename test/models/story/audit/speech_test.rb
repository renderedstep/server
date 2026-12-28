require "test_helper"

# `speech_dropped`: the character's own answer carried the words they said, the
# engine recorded them, and the narration was told to keep them.
class Story::Audit::SpeechTest < ActiveSupport::TestCase
  setup do
    @story = create(:story)
    @room = create(:location, story: @story, name: "The Cloakroom")
    @wren = create(:character, story: @story, fullname: "Wren Halloway")
  end

  def scene_saying(prose, recorded)
    scene = create(:scene, story: @story, location: @room, description: prose, story_timestamp: @story.start_time)
    create(:interaction, character: @wren, scene: scene, location: @room, spoken_line: recorded)
    scene
  end

  def found = Story::Audit.new(@story).flags.select { |flag| flag.code == :speech_dropped }

  test "prose that keeps the recorded words is clean, whatever its quote marks and case" do
    scene_saying("Wren turns to you. “Sit down, and tell me what you saw.”", "sit down and tell me what you saw")

    assert_empty found
  end

  test "prose that changes the words is a contradiction naming the speaker and the recorded line" do
    scene = scene_saying(%(Wren turns to you. "Take a seat," she says.), "Sit down, and tell me what you saw.")

    assert_equal [ scene ], found.map(&:scene)
    assert_predicate found.first, :contradiction?
    assert_equal "Wren Halloway", found.first.evidence[:speaker]
    assert_equal "Sit down, and tell me what you saw.", found.first.evidence["the records say"]
  end

  test "a row with no recorded line is not judged" do
    scene_saying(%(Wren turns to you. "Take a seat," she says.), nil)

    assert_empty found
    assert_equal 0, Story::Audit.new(@story).judgeable_for(:speech_dropped)
  end

  test "a scene with a recorded line is in the check's denominator" do
    scene_saying(%("Take a seat."), "Take a seat.")

    assert_equal 1, Story::Audit.new(@story).judgeable_for(:speech_dropped)
  end
end
