require "test_helper"

class RectilinearMapTest < ActionDispatch::IntegrationTest
  test "a malformed outline is listed as invalid and never drawn as its rectangle" do
    document = WorldSeed.parse(Rails.root.join("test/fixtures/files/rectilinear/world.yml").read)
    story = WorldSeed::Loader.new(document).load!
    Location.where(id: story.opening_location.id).update_all("floor_shape = '{'")
    get story_map_path(story)
    assert_response :success
    assert_select "svg.map-plan polygon.room", 1
    assert_select "svg.map-plan rect.room", 1
    assert_select ".unplaced .warn", text: /Invalid floor shape:.*no rectangle was substituted/
  end

  test "the shared renderer draws real L outlines and the recess door with interior labels" do
    document = WorldSeed.parse(Rails.root.join("test/fixtures/files/rectilinear/world.yml").read)
    story = WorldSeed::Loader.new(document).load!
    before = story.locations.order(:id).pluck(:id, :floor_shape, :x, :y, :z, :width, :depth)
    get story_map_path(story)
    assert_response :success
    assert_select "svg.map-plan polygon.room", 2
    assert_select "svg.map-plan rect.room", 1
    assert_select 'polygon.room[points="0,0 88,0 88,33 44,33 44,88 0,88"]', 2
    assert_select 'line.door[x1="44"][x2="44"][y1="49.5"][y2="71.5"]', 1
    assert_select ".map-room-key span", text: "L-shaped, 44 square paces", count: 2
    assert_select ".map-way-key li", text: /occupied overlap, exact landing not recorded/, count: 2
    map = Story::Map.new(story)
    map.measured_plans.sole.storeys.each do |storey|
      storey.rooms.select(&:region).each do |room|
        # Every corner of the label's rectangular support is occupied floor,
        # not merely the enclosing rectangle's middle (which is a recess).
        support = room.label_band
        assert_not support.contains?(room.region.anchor), "reserve the overlap/party anchor for its marker"
        [ support.x, support.x + support.width - 1 ].product([ support.y, support.y + support.depth - 1 ]).each do |x, y|
          assert room.region.contains?(Location::Spot.new(x, y))
        end
      end
    end
    assert_equal before, story.locations.order(:id).pluck(:id, :floor_shape, :x, :y, :z, :width, :depth)
  end
end
