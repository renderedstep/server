require "test_helper"

class Town::PlanTest < ActiveSupport::TestCase
  setup do
    @town = create(:town, streets: 1, square: true)
    @town.location.update!(width: 40, depth: 30)
    create(:town_strip, town: @town)
    create(:town_strip, town: @town, position: 1, kind: Town::STREET, x: 20, y: 7, width: 20, depth: 6)
    create(:plot, town: @town)
  end

  def codes = Town::Plan.of(@town.reload).problems.map(&:code)

  test "a sound plan has no problem, and its count is the row's" do
    assert_empty codes
    plan = Town::Plan.of(@town)
    assert_equal [ 1, true ], [ plan.streets, plan.square? ]
    assert_empty plan.count_problems(@town)
  end

  test "each rule of the reader is named" do
    create(:plot, town: @town, position: 1, strip: 7, x: 30, y: 20, width: 4, depth: 4, door_x: 31, door_y: 20)
    create(:plot, town: @town, position: 2, x: 8, width: 4, door_x: 9)
    create(:plot, town: @town, position: 3, x: 34, y: 25, door_x: 36, door_y: 25)
    create(:plot, town: @town, position: 4, strip: 1, side: "north", x: 22, y: 0, width: 6, depth: 7, door_x: 24, door_y: 3)
    create(:town_strip, town: @town, position: 2, kind: Town::STREET, x: 0, y: 28, width: 50, depth: 4)

    assert_equal %i[strip_outside_the_town plot_on_no_strip plot_outside_the_town plot_off_its_street
                    door_off_the_shared_edge plots_overlap].sort, codes.sort
  end

  test "two strips under one name are named, since a name is one room" do
    @town.strips.find_by!(position: 0).update!(name: "the market square")
    @town.strips.find_by!(position: 1).update!(name: "The Market Square")

    assert_equal [ :strip_named_twice ], codes
    @town.strips.find_by!(position: 1).update!(name: "the long row")
    assert_empty codes
  end

  test "a row whose count is not its plan's is named" do
    @town.update!(streets: 4)

    assert_equal [ :town_count_off_its_plan ], Town::Plan.of(@town).count_problems(@town).map(&:code)
  end
end
