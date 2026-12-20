require "test_helper"
require Rails.root.join("db/migrate/20261220004929_add_rectilinear_floors")

class RectilinearMigrationTest < ActiveSupport::TestCase
  test "the new columns remain nullable with no opt-in default" do
    [ Location.columns_hash.fetch("floor_shape"), Story.columns_hash.fetch("layout_profile") ].each do |column|
      assert column.null
      assert_nil column.default
    end
    assert_nil create(:story).reload.layout_profile
    assert_nil create(:location).reload.floor_shape
  end

  test "rollback refuses before discarding a recorded outline" do
    room = create(:location, x: 0, y: 0, z: 0, width: 8, depth: 8, floor_shape: build(:floor_shape).to_h)
    before = room.attributes
    assert_raises(ActiveRecord::IrreversibleMigration) { AddRectilinearFloors.new.down }
    assert_equal before, room.reload.attributes
    assert Story.column_names.include?("layout_profile")
  end
end
