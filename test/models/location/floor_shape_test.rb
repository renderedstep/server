require "test_helper"

class Location::FloorShapeTest < ActiveSupport::TestCase
  test "the worked L is 44 occupied cells and not its 64-cell envelope" do
    floor = build(:floor_shape)
    assert_equal 44, floor.area
    assert_equal "L-shaped", floor.label
    assert_equal 44, (0...8).sum { |x| (0...8).count { |y| floor.contains?(Location::Spot.new(x, y)) } }
    assert_not floor.contains?(Location::Spot.new(5, 5))
    assert floor.contains?(floor.anchor)
    assert floor.frozen?
    assert floor.shape.fetch("vertices").all?(&:frozen?)
    100.times { |seed| assert floor.contains?(floor.sample(seed: seed)) }
    assert_equal Location::Spot.new(4, 2), floor.clamp(Location::Spot.new(4, 3))
  end

  test "interlocking envelopes do not overlap and share the real recess wall" do
    floor = build(:floor_shape)
    back = Location::Box.new(x: 4, y: 3, z: 0, width: 4, depth: 5)
    assert_not Location::FloorShape.overlap?(floor, back)
    assert_not Location::FloorShape.overlap?(back, floor)
    assert_equal [ :x, 4, 3, 8 ], floor.shared_wall(back)
    assert_not floor.shares_ground?(back.with(z: 1))
  end

  test "null is the old box and unsupported or incomplete shapes never are" do
    row = build(:floor_shape).attributes.deep_dup
    assert_instance_of Location::Box, Location::FloorShape.of(row.merge("floor_shape" => nil))
    assert_raises(Location::FloorShape::Invalid) { Location::FloorShape.new(row.merge("width" => nil)) }
    row["floor_shape"]["version"] = 2
    assert_raises(Location::FloorShape::Invalid) { Location::FloorShape.of(row) }
    assert_raises(Location::FloorShape::Invalid) { Location::FloorShape.of(row.merge("floor_shape" => "bad")) }
  end

  test "the location rejects bad floor shapes but a diagnostic read preserves corrupt JSON" do
    room = build(:location, **build(:floor_shape).attributes.symbolize_keys)
    assert room.valid?, room.errors.full_messages.inspect
    room.floor_shape["version"] = 99
    assert_not room.valid?
    assert room.errors[:floor_shape].any?
    room.floor_shape = nil
    room.save!
    Location.where(id: room.id).update_all("floor_shape = '{'")
    room.reload
    assert_equal "{", room.floor_shape_payload
    assert_raises(Location::FloorShape::Invalid) { room.floor_region }
    assert_not room.valid?
  end

  test "shape generation is off by default and unknown profiles fail validation" do
    story = build(:story)
    assert_nil story.layout_profile
    story.layout_profile = "future"
    assert_not story.valid?
    story.layout_profile = "rectilinear_v1"
    assert story.valid?, story.errors.full_messages.inspect
  end
end
