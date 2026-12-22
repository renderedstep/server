require "test_helper"

class PlotTest < ActiveSupport::TestCase
  test "the factory builds a valid plot" do
    assert_predicate build(:plot), :valid?
  end

  test "a plot stands on a side, names a building kind or none, and one building has one plot" do
    assert_not build(:plot, side: "up").valid?
    assert_not build(:plot, kind: "castle").valid?
    assert_predicate build(:plot, kind: nil), :valid?
    assert_not build(:plot, depth: 0).valid?

    building = create(:location, :stub, width: 8, depth: 7)
    plot = create(:plot, building: building)
    assert_not build(:plot, town: plot.town, position: 1, building: building).valid?
  end

  test "the wall a building fronts its street with faces the side it stands on" do
    assert_equal({ "north" => "south", "south" => "north", "east" => "west", "west" => "east" },
                 Location::Box::WALLS.index_with { |side| Plot.facing(side) })
  end

  test "it touches its strip across its frontage wall, and its door is on the edge they share" do
    strip = create(:town_strip)
    plot = build(:plot, town: strip.town)
    strip.town.strips.reload

    assert_predicate plot, :touches_its_strip?
    assert_predicate plot, :door_on_the_shared_edge?

    assert_not build(:plot, town: strip.town, door_y: 21).door_on_the_shared_edge?, "a cell off the frontage wall"
    assert_not build(:plot, town: strip.town, x: 16, door_x: 22).door_on_the_shared_edge?, "a cell past the shared run"
    assert_not build(:plot, town: strip.town, side: "north").touches_its_strip?, "the strip is not across that wall"
    assert_not build(:plot, town: strip.town, y: 22, door_y: 22).touches_its_strip?, "a gap between them"
    assert_nil build(:plot, town: strip.town, strip: 3).strip_row
  end
end
