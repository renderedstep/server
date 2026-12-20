require "test_helper"

class Update::RectilinearFloorsTest < ActiveSupport::TestCase
  test "the registered rollout check never backfills or enables a profile" do
    story = create(:story)
    room = create(:location, story: story)
    before = [ story.attributes, room.attributes ]
    assert_includes Update::REGISTRY, Update::Steps::RectilinearFloors
    assert_not Update::Steps::RectilinearFloors.model_calls?
    [ false, true ].each do |dry_run|
      assert_not Update::Steps::RectilinearFloors.new(dry_run: dry_run).call.changed?
      assert_equal before, [ story.reload.attributes, room.reload.attributes ]
    end
  end

  test "a corrupt outline is reported by hand and is not repaired" do
    room = create(:location)
    room.update_columns(floor_shape: { version: 42 })
    before = room.attributes
    report = Update::Steps::RectilinearFloors.new.call
    assert_not report.changed?
    assert report.lines.any? { |line| line.include?("[by hand]") }
    assert_equal before, room.reload.attributes
  end
end
