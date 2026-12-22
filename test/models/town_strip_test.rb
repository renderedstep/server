require "test_helper"

class TownStripTest < ActiveSupport::TestCase
  test "the factory builds a valid strip" do
    assert_predicate build(:town_strip), :valid?
  end

  test "a strip is a kind of place, a whole rectangle, and one per position in its town" do
    assert_not build(:town_strip, kind: "moat").valid?
    assert_not build(:town_strip, width: 0).valid?
    assert_not build(:town_strip, x: 1.5).valid?
    strip = create(:town_strip)
    assert_not build(:town_strip, town: strip.town).valid?
    assert_predicate build(:town_strip, town: strip.town, position: 1), :valid?
  end

  test "a strip may carry a room's name, short enough to be one" do
    assert_predicate build(:town_strip, name: "the market square"), :valid?
    assert_not build(:town_strip, name: "x" * Location::RoomName::LIMIT).valid?
    assert_nil build(:town_strip).name
  end

  test "a strip may carry the street it is a stretch of, words a lot's name can end in" do
    assert_predicate build(:town_strip, name: "Low Row, by the fields", street: "Low Row"), :valid?
    assert_not build(:town_strip, street: "Low Row, east").valid?
    assert_not build(:town_strip, street: "x" * Location::RoomName::LIMIT).valid?
    assert_nil build(:town_strip).street
  end

  test "its box is its rectangle on the ground storey" do
    assert_equal Location::Box.new(x: 0, y: 0, z: 0, width: 20, depth: 20), build(:town_strip).box
  end

  test "a town's strips go with it" do
    strip = create(:town_strip)
    strip.town.destroy!

    assert_not TownStrip.exists?(strip.id)
  end
end
