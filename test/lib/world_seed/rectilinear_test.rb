require "test_helper"

class WorldSeed::RectilinearTest < ActiveSupport::TestCase
  def document
    WorldSeed.parse(Rails.root.join("test/fixtures/files/rectilinear/world.yml").read)
  end

  test "seed export snapshot and fork retain the exact occupied floor and profile" do
    story = WorldSeed::Loader.new(document).load!
    before = story.locations.order(:id).map { |room| [ room.name, room.floor_shape, room.box ] }
    exported = WorldSeed::Exporter.new(story).document
    assert_equal "rectilinear_v1", exported.dig("story", "layout_profile")
    assert_equal document["locations"].first["floor_shape"], exported["locations"].first["floor_shape"]
    Story::Snapshot.capture!(story)
    forked = Story::Fork.new(story).create!
    assert_equal before, forked.locations.order(:id).map { |room| [ room.name, room.floor_shape, room.box ] }
    assert_equal "rectilinear_v1", forked.layout_profile
    assert_equal before, story.reload.locations.order(:id).map { |room| [ room.name, room.floor_shape, room.box ] }
    WorldSeed::Loader.new(exported).load!
    assert_equal before, story.reload.locations.order(:id).map { |room| [ room.name, room.floor_shape, room.box ] }
  end

  test "a shaped floor exports all siblings supplies and guards without rerolling its recipe" do
    story = WorldSeed::Loader.new(document).load!
    house = story.locations.find_by!(name: "The Old House")
    hall = story.opening_location
    back = story.locations.find_by!(name: "The Back Room")
    create(:floor, location: house)
    create(:character, story: story, fullname: "The Survey Guard", nickname: "Guard", age: 30, sex: "male",
                       posted_to: house, location: back, x: 5, y: 4)
    [ hall, back ].each do |room|
      create(:item, character: nil, location: room, name: "a ration", supply: "floor", use_kind: "healing", x: room.x, y: room.y)
    end
    source = WorldSeed::Exporter.new(story).document
    assert_equal 4, source.fetch("locations").size
    source.fetch("story")["title"] = "A Retained Shaped Floor"
    restored = WorldSeed::Loader.new(source).load!
    assert_equal [ 8, 8 ], restored.locations.find_by!(name: house.name).attributes.values_at("width", "depth")
    assert_equal 3, restored.locations.where.not(parent_location_id: nil).count
    assert_equal hall.floor_shape, restored.opening_location.floor_shape
    assert_equal 2, Item.templates.where(location_id: restored.locations.select(:id), supply: "floor").count
    guard = restored.characters.find_by!(fullname: "The Survey Guard")
    assert_equal "The Back Room", guard.location.name
    assert_equal "The Old House", guard.posted_to.name
    assert_equal [ 5, 4 ], [ guard.x, guard.y ]
    WorldSeed::Loader.new(source).load!
    assert_equal 2, Item.templates.where(location_id: restored.locations.select(:id), supply: "floor").count
  end

  test "the seed reader refuses unknown shapes and furniture in a recess before writing" do
    invalid = document
    invalid["locations"].first["items"].first.merge!("x" => 5, "y" => 5)
    assert_no_difference "Story.count" do
      error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(invalid).load! }
      assert_match "outside the room", error.message
    end
    invalid = document
    invalid["locations"].first["floor_shape"]["version"] = 2
    assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(invalid).load! }
  end

  test "the doctor accepts interlocking rooms and reports bad geometry without repair" do
    story = WorldSeed::Loader.new(document).load!
    before = story.locations.order(:id).pluck(:id, :floor_shape, :x, :y, :width, :depth)
    findings = Story::Doctor.new(story).findings
    assert_not findings.any? { |f| f.code == :overlapping_sibling_locations || f.code == :door_between_rooms_that_share_no_wall }
    assert_equal before, story.locations.order(:id).pluck(:id, :floor_shape, :x, :y, :width, :depth)
    coin = Item.templates.find_by!(name: "red coin")
    coin.update_columns(x: 5, y: 5)
    finding = Story::Doctor.new(story).findings.find { |f| f.code == :outside_occupied_floor }
    assert finding
    assert_equal :manual, finding.remedy
    room = story.opening_location
    room.update_columns(floor_shape: { version: 99 })
    finding = Story::Doctor.new(story).findings.find { |f| f.code == :invalid_floor_shape }
    assert finding
    assert_equal :manual, finding.remedy
  end

  test "the writer gets the survey and the narrator gets only the approved short plan" do
    story = WorldSeed::Loader.new(document).load!
    room = story.opening_location
    plan = Location::Plan.for(room)
    assert_match "Its floor boundary, in paces", plan.to_prompt
    assert_match "a door in the east-facing wall segment from (4, 3) to (4, 8)", plan.to_prompt
    assert_match "This is an L-shaped room.", plan.to_narrator_prompt
    assert_match "a door in the east wall, to The Back Room", plan.to_narrator_prompt
    assert_no_match(/enclosing rectangle|floor boundary|wall segment|\(4, 3\)/, plan.to_narrator_prompt)
    assert_equal 44, plan.to_h.fetch("area")
    assert_equal({ "from" => [ 4, 3 ], "to" => [ 4, 8 ] }, plan.to_h.fetch("doors").first.fetch("segment"))
  end
end
