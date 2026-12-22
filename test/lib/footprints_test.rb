require "test_helper"

# FOOTPRINTS, through the real extension: a world file's `footprint:` loads
# and exports back; a bad one is refused before anything is written; the
# world places a thing by the floor it takes up, clear of what already
# stands there; the post-pull step gives every world thing and person a
# laid-out room holds with no spot one, and each game's copy its world row's,
# once; the doctor then reports nothing; and the map draws each as a shape of
# its size at its spot. Skipped where the extension is not built.
class FootprintsTest < ActiveSupport::TestCase
  # The engine reads what Ruby committed, on a scratch copy of this
  # database, so nothing here may sit inside the suite's transaction.
  self.use_transactional_tests = false

  setup do
    skip "the Rust engine's extension is not built (bin/rails engine:build)" if Playthrough::RustEngine.extension.nil?
  end

  test "a world file's footprint loads, exports back, and a bad one is refused" do
    on_a_copy do
      document = interior_document
      taproom = document["locations"].find { |room| room["name"] == "The Taproom" }
      taproom["items"] << { "name" => "box bed", "description" => "A bed in a cupboard.", "holds" => "nothing",
                            "footprint" => [ 2, 1 ] }
      story = WorldSeed::Loader.new(document).load!

      bed = story.locations.find_by!(name: "The Taproom").items.templates.find_by!(name: "box bed")
      assert_equal [ 2, 1 ], [ bed.footprint_width, bed.footprint_depth ]
      assert_equal [ 2, 1 ], Playthrough::RustEngine.footprint(bed)
      exported = WorldSeed::Exporter.new(story).document
      room = exported["locations"].find { |place| place["name"] == "The Taproom" }
      assert_equal [ 2, 1 ], room["items"].find { |item| item["name"] == "box bed" }["footprint"]

      [ [ 2 ], [ 0, 1 ], "2 by 1" ].each do |bad|
        broken = interior_document
        broken["locations"].find { |place| place["name"] == "The Taproom" }["items"].first["footprint"] = bad
        error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(broken).load! }
        assert_match(/footprint/, error.message)
      end
    end
  end

  test "the world places a thing by its footprint, clear of what stands in the room" do
    on_a_copy do
      story = WorldSeed::Loader.new(interior_document).load!
      taproom = story.locations.find_by!(name: "The Taproom")
      key = taproom.items.templates.find_by!(name: "brass tap key")
      table = taproom.items.create!(name: "table", description: "A long table.", tier: "fixture", holds: "top", bulk: "immovable")

      spot = Location::Placement.in_the_world(taproom, table)
      assert_equal [ 2, 1 ], Playthrough::RustEngine.footprint(table)
      cells = [ [ spot[:x], spot[:y] ], [ spot[:x] + 1, spot[:y] ] ]
      assert cells.all? { |x, y| taproom.box.contains?(Location::Spot.new(x: x, y: y)) }, spot.inspect
      assert_not_includes cells, [ key.x, key.y ]
      nell = story.characters.find_by!(fullname: "Nell Cawsand")
      assert_not_includes cells, [ nell.x, nell.y ]
    end
  end

  test "the post-pull step places every unplaced world thing and person once, and the doctor and the map agree" do
    on_a_copy do
      story = WorldSeed::Loader.new(interior_document).load!
      taproom = story.locations.find_by!(name: "The Taproom")
      made = ->(name, **rest) { taproom.items.create!(name: name, description: "The #{name}.", tier: "fixture", holds: "nothing", bulk: "immovable", **rest) }
      table = made.call("table")
      stove = made.call("stove")
      bed = made.call("box bed", footprint_width: 2, footprint_depth: 1)
      ida = create(:character, story: story, location: taproom, fullname: "Ida Marsh")
      playthrough = create(:playthrough, story: story, current_location: taproom)
      copy = Item.of_playthrough(playthrough).find_by!(template: table)

      dry = Update::Steps::PlaceUnplaced.new(dry_run: true).call
      line = dry.lines.find { |said| said.start_with?("#{story.title}:") }
      assert_equal "#{story.title}: would place 3 thing(s), 1 person(s) and 3 game copy(ies) in The Taproom", line
      assert_nil table.reload.x

      Update::Steps::PlaceUnplaced.new.call
      placed = [ table, stove, bed ].map(&:reload)
      assert placed.all? { |item| item.x && item.y }
      assert_equal [ table.x, table.y ], [ copy.reload.x, copy.y ]
      assert ida.reload.x
      assert_nil Update::Steps::PlaceUnplaced.new.call.lines.find { |said| said.start_with?("#{story.title}:") }

      codes = Story::Doctor.new(story).findings.map(&:code)
      assert_not_includes codes, :footprint_out_of_bounds
      assert_not_includes codes, :footprints_overlap

      storey = Story::Map.new(story, playthrough: playthrough).interiors.sole.storeys.sole
      markers = storey.markers.select { |marker| marker.location_id == taproom.id }
      assert_includes markers.map(&:name), "Ida Marsh"
      drawn = markers.find { |marker| marker.name == "table" }
      assert_equal [ 2, 1 ], drawn.paces
      assert_equal [ table.x * Story::Map::PACE, table.y * Story::Map::PACE ], [ drawn.x, drawn.y ]
      assert_equal [ 2 * Story::Map::PACE, Story::Map::PACE ], [ drawn.width, drawn.height ]
      assert_equal 1, markers.count { |marker| marker.name == "table" }, "the map shows the game's own copies, not the world's rows too"
    end
  end

  test "the doctor reports a footprint past the floor and two on the same floor" do
    on_a_copy do
      story = WorldSeed::Loader.new(interior_document).load!
      taproom = story.locations.find_by!(name: "The Taproom")
      taproom.items.create!(name: "table", description: "The table.", tier: "fixture", holds: "top", bulk: "immovable", x: 6, y: 0)
      key = taproom.items.templates.find_by!(name: "brass tap key")
      taproom.items.create!(name: "stool", description: "The stool.", tier: "fixture", holds: "nothing", bulk: "immovable", x: key.x, y: key.y)

      codes = Story::Doctor.new(story).findings.map(&:code)
      assert_includes codes, :footprint_out_of_bounds
      assert_includes codes, :footprints_overlap
    end
  end

  private

  def on_a_copy(&)
    Dir.mktmpdir do |directory|
      file = File.join(directory, "footprints.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      EngineSweep::Parity::InProcess.new(:rust).on_file(file, &)
    end
  end

  def interior_document
    WorldSeed.parse(File.read(Rails.root.join("test/fixtures/files/a-world-with-an-interior.yml")))
  end
end
