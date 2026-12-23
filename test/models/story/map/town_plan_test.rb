require "test_helper"

class Story::Map::TownPlanTest < ActiveSupport::TestCase
  # A planned town of one square, a seeded building on a plot, a lot the
  # plan dealt, and a stair from the square to a place with no position.
  def planned_town
    story = create(:story)
    town_place = create(:location, :stub, story: story, name: "Pitmouth", width: 240, depth: 120)
    town = create(:town, location: town_place)
    create(:town_strip, town: town, position: 0, kind: "square", x: 40, y: 20, width: 30, depth: 20, name: "the square")
    square = create(:location, :stub, story: story, name: "the square", parent_location: town_place, x: 40, y: 20, z: 0, width: 30, depth: 20, kind: "square")
    home = create(:location, :stub, story: story, name: "The Marsh House", parent_location: town_place, width: 6, depth: 5, kind: "house")
    kitchen = create(:location, story: story, name: "The Marsh Kitchen", parent_location: home, x: 0, y: 0, z: 0, width: 6, depth: 5)
    lot = create(:location, :stub, story: story, name: "the first house on the square", parent_location: town_place, width: 8, depth: 7, kind: "house")
    create(:plot, town: town, position: 0, strip: 0, side: "north", x: 50, y: 13, width: 6, depth: 7, door_x: 52, door_y: 19, kind: nil, building: home)
    create(:plot, town: town, position: 1, strip: 0, side: "south", x: 40, y: 40, width: 8, depth: 7, door_x: 43, door_y: 40, kind: "house", building: lot)
    below = create(:location, :stub, story: story, name: "The First Floor", width: 6, depth: 6)
    create(:location_connection, location: square, connected_location: below, travel_method: "taking stairs")
    create(:location_connection, location: below, connected_location: square, travel_method: "taking stairs")
    [ story, kitchen ]
  end

  test "a planned town is drawn as a town plan from its rows and nothing else" do
    story, kitchen = planned_town
    story.define_singleton_method(:opening_location) { kitchen }
    map = Story::Map.new(story)

    plan = map.town_plans.sole
    assert_equal "Pitmouth", plan.name
    assert_not_includes map.floor_plans.map(&:place), plan.interior.place
    assert_equal [ "the square" ], plan.grounds.map(&:name)
    assert_equal [ "the square" ], plan.stretches.map { |stretch| stretch.room.name }

    home, lot = plan.buildings
    assert home.named, "a building the world seeds on its plot is the world's"
    assert home.home, "the building the game begins in is marked"
    assert_not lot.named, "a lot the plan dealt is the plan's"
    assert_equal [ 52, 19 ], [ home.door_x, home.door_y ]

    way = plan.ways_out.sole
    assert_equal "The First Floor", way.to
    assert_match(/\Aplace-\d+\z/, way.anchor)
  end

  test "labels name the world's buildings and the stair, stay inside the drawing, and do not overlap" do
    story, kitchen = planned_town
    story.define_singleton_method(:opening_location) { kitchen }
    plan = Story::Map.new(story).town_plans.sole

    Story::Map::TownPlan::TYPE.each_key do |width|
      labels = plan.labels(width)
      texts = labels.flat_map(&:lines)
      assert_includes texts, "The Marsh House"
      assert_includes texts, "stairs to The First Floor"
      assert_not_includes texts, "the first house on the square"
      labels.each do |label|
        assert label.left >= 0 && label.top >= 0 && label.left + label.width <= plan.width && label.top + label.height <= plan.height, label.lines.inspect
      end
      labels.combination(2).each do |a, b|
        assert_not a.overlaps?(b.left, b.top, b.width, b.height), "#{a.lines} overlaps #{b.lines} at #{width}"
      end
    end
  end

  # A town the engine draws can be under a hundred paces across, and the page
  # scales it up to the same width as Pitmouth's five hundred; type sized for
  # Pitmouth would then swamp it.
  test "labels are sized to the town, so a small town's come out the size of a large one's on the screen" do
    story, kitchen = planned_town
    story.define_singleton_method(:opening_location) { kitchen }
    plan = Story::Map.new(story).town_plans.sole
    share = plan.width / Story::Map::TownPlan::TYPE_ACROSS
    assert_operator share, :<, 1

    Story::Map::TownPlan::TYPE.each do |width, sizes|
      assert_in_delta sizes[:place] * share, plan.type(width)[:place], 0.0001
      assert_in_delta sizes[:place] * share, plan.labels(width).find { |label| label.lines == [ "The Marsh House" ] }.size, 0.0001
    end

    plan.define_singleton_method(:width) { 600 }
    assert_equal Story::Map::TownPlan::TYPE[:narrow], plan.type(:narrow), "a town as wide as Pitmouth keeps the type as it is"
  end

  test "the scale bars are round numbers of metres and paces" do
    story, = planned_town
    plan = Story::Map.new(story).town_plans.sole

    assert_includes [ 1, 2, 5, 10, 20, 50, 100 ], plan.paces_bar[:value]
    assert_in_delta plan.paces_bar[:value].fdiv(plan.width) * 100, plan.paces_bar[:percent], 0.001
    assert_in_delta plan.metres_bar[:value] / Location::Box::METRES_PER_PACE / plan.width * 100, plan.metres_bar[:percent], 0.001
  end
end
