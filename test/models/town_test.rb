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

  test "the most frontages is every doorway of a drawn plan less the two each join between its rooms takes" do
    assert_equal 12, Town.most_frontages(1)
    assert_equal 22, Town.most_frontages(2)
    assert_equal 42, Town.most_frontages(4)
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

  test "a town with a strip is planned, and its stretches take the designed doorway cap" do
    town = create(:town)
    assert_not town.planned?
    assert_equal Location::ExitsSchema::MAX_EXITS, town.door_cap

    create(:town_strip, town: town)
    assert_predicate town.reload, :planned?
    assert_equal Town::DESIGNED_MAX_EXITS, town.door_cap

    place = town.location
    street = create(:location, :stub, story: place.story, parent_location: place, x: 0, y: 0, z: 0, width: 20, depth: 20)
    building = create(:location, :stub, story: place.story, parent_location: place, width: 8, depth: 7)
    assert_equal Town::DESIGNED_MAX_EXITS, Town.door_cap_of(street)
    assert_equal Location::ExitsSchema::MAX_EXITS, Town.door_cap_of(building), "a building is not a stretch"
    assert_equal Location::ExitsSchema::MAX_EXITS, Town.door_cap_of(place)
  end

  test "a building on a plot fronts its street on the plot's side, never rolled" do
    town = create(:town)
    building = create(:location, :stub, story: town.location.story, parent_location: town.location, width: 8, depth: 7)
    create(:plot, town: town, building: building, side: "west")

    assert_equal "west", Town.frontage_side(town.location.story_id, building.id, %w[north east])
  end
end
