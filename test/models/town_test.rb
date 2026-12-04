require "test_helper"

class TownTest < ActiveSupport::TestCase
  test "the factory builds a valid town" do
    assert_predicate build(:town), :valid?
  end

  test "a town is a whole number of streets from none up" do
    assert_predicate build(:town, streets: 0), :valid?
    assert_predicate build(:town, streets: Town::MOST_STREETS + 1), :valid?, "the engine reads a larger count as MOST_STREETS"
    [ -1, 2.5, nil ].each do |streets|
      assert_not build(:town, streets: streets).valid?, "#{streets.inspect} streets is not a town"
    end
  end

  test "whether it has a square is true or false" do
    assert_predicate build(:town, square: false), :valid?
    assert_not build(:town, square: nil).valid?
  end

  test "a place is one town at most" do
    town = create(:town)

    assert_not build(:town, location: town.location).valid?
  end

  test "the room count is the engine's: streets up to the most, the square, and at least one" do
    assert_equal 4, Town.room_count(3, square: true)
    assert_equal 3, Town.room_count(3, square: false)
    assert_equal 1, Town.room_count(0, square: false), "the engine always lays out at least one street"
    assert_equal 1, Town.room_count(0, square: true)
    assert_equal Town::MOST_STREETS + 1, Town.room_count(Town::MOST_STREETS + 50, square: true)
    assert_equal 4, build(:town).rooms
  end

  test "the most frontages is every doorway less the two each serpentine join takes" do
    assert_equal 4, Town.most_frontages(1)
    assert_equal 6, Town.most_frontages(2)
    assert_equal 10, Town.most_frontages(4)
  end

  test "a frontage side is drawn from the open sides, the same every time, and from all four with none open" do
    side = Town.frontage_side(7, 42, %w[north west])

    assert_includes %w[north west], side
    assert_equal side, Town.frontage_side(7, 42, %w[north west])
    assert_equal "east", Town.frontage_side(7, 42, %w[east])
    assert_includes Location::Box::WALLS, Town.frontage_side(7, 42, [])
  end

  test "a town is laid out once a room of it has a box, and a building of it never counts" do
    town = create(:town)
    place = town.location
    place.update!(width: 40, depth: 40)
    create(:location, :stub, story: place.story, parent_location: place, width: 8, depth: 8, kind: "smithy")

    assert_not town.laid_out?

    street = create(:location, :stub, story: place.story, parent_location: place, x: 0, y: 0, z: 0, width: 20, depth: 20)

    assert_predicate town, :laid_out?
    assert_equal [ street ], town.streets_laid_out.to_a
  end

  test "a town goes with its place" do
    town = create(:town)

    town.location.destroy!

    assert_not Town.exists?(town.id)
  end
end
