require "test_helper"

class Renpy::PlacementTest < ActiveSupport::TestCase
  setup do
    @story = create(:story)
    @room = create(:location, story: @story)
    @hero = create(:character, story: @story, is_protagonist: true, sex: "female", age: 30)
    @people = Array.new(4) { |i| create(:character, story: @story, sex: "male", age: 40, fullname: "Person #{i}") }
  end

  def scene_with(cast, **attributes)
    scene = create(:scene, story: @story, location: @room, **attributes)
    scene.characters = cast
    scene
  end

  def positions(scene) = Renpy::Placement.new(scene, protagonist: @hero).positions.transform_keys(&:fullname)

  test "one person stands at the right, and the protagonist never stands" do
    scene = scene_with([ @hero, @people[0] ])

    assert_equal({ "Person 0" => "right" }, positions(scene))
  end

  test "with nobody spoken to, people take right, left, then centre in id order" do
    scene = scene_with(@people.first(3).reverse + [ @hero ])

    assert_equal({ "Person 0" => "right", "Person 1" => "left", "Person 2" => "center" }, positions(scene))
  end

  test "the person spoken to is centred and the others fill right then left" do
    scene = scene_with(@people.first(3) + [ @hero ], resolved_action: "talk", acted_on: @people[2])

    assert_equal({ "Person 2" => "center", "Person 0" => "right", "Person 1" => "left" }, positions(scene))
  end

  test "more people than places: the one spoken to and the first by id stand, the rest are not drawn" do
    scene = scene_with(@people, resolved_action: "talk", acted_on: @people[3])

    assert_equal({ "Person 3" => "center", "Person 0" => "right", "Person 1" => "left" }, positions(scene))
  end

  test "the person spoken to stands even when the cast row does not list them" do
    scene = scene_with([ @people[0] ], resolved_action: "talk", acted_on: @people[1])

    assert_equal({ "Person 1" => "center", "Person 0" => "right" }, positions(scene))
  end

  test "acting on somebody without talking to them does not centre them" do
    scene = scene_with([ @people[0], @people[1] ], resolved_action: "attack", acted_on: @people[1])

    assert_equal({ "Person 0" => "right", "Person 1" => "left" }, positions(scene))
  end

  test "an empty room stands nobody" do
    assert_empty positions(scene_with([ @hero ]))
  end
end
