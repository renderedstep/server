require "test_helper"

# WINDOWS (TA-94's unrecorded windows, TA-101 part "windows"): a window is a
# fixed item on a cell against an outside wall of its room -- a wall no sibling
# room shares, every wall of a room standing alone -- and the kits' windowsill
# is drawn there too. The rule is the engine's (`footprint.rs`); these go
# through the real extension, and read "outside" from `Location::Box`, the
# other statement of where two rooms share a wall. Skipped where the extension
# is not built.
class WindowsTest < ActiveSupport::TestCase
  # The engine reads what Ruby committed, on a scratch copy of this database.
  self.use_transactional_tests = false

  PIECES = [ "window", "barred window", "windowsill" ].freeze
  ROWS = 1..60

  setup do
    skip "the Rust engine's extension is not built (bin/rails engine:build)" if Playthrough::RustEngine.extension.nil?
  end

  test "a room beside another draws its windows and sills only on the walls the other does not share" do
    on_a_copy do
      story = WorldSeed::Loader.new(interior_document).load!
      taproom = story.locations.find_by!(name: "The Taproom")
      back_room = story.locations.find_by!(name: "The Back Room")
      assert taproom.box.shares_a_wall?(back_room.box), "the layout has to share a wall for this to mean anything"

      [ taproom, back_room ].each do |room|
        outside = Location::Box::WALLS.reject { |wall| room.siblings.any? { |other| room.box.wall_towards(other.box) == wall } }
        assert_equal 3, outside.size
        each_window_in(room) do |name, spot|
          assert outside.any? { |wall| against?(room.box, wall, spot) },
                 "#{name} in #{room.name} stands at #{spot[:x]},#{spot[:y]}, off its outside walls #{outside.join(', ')}"
        end
      end
    end
  end

  test "a room standing alone offers every one of its four walls" do
    on_a_copy do
      story = WorldSeed::Loader.new(interior_document).load!
      lone = create(:location, story: story, name: "Lunar Room 3", x: 0, y: 0, z: 0, width: 6, depth: 5)
      assert_empty lone.siblings

      walls = Set.new
      each_window_in(lone, names: [ "window" ]) do |_, spot|
        hit = Location::Box::WALLS.select { |wall| against?(lone.box, wall, spot) }
        assert_not_empty hit, "a window at #{spot[:x]},#{spot[:y]} is inside the room"
        walls.merge(hit)
      end
      assert_equal Location::Box::WALLS.to_set, walls
    end
  end

  test "a window and a sill keep off the cells a room's doorway uses" do
    on_a_copy do
      story = WorldSeed::Loader.new(interior_document).load!
      taproom = story.locations.find_by!(name: "The Taproom")
      back_room = story.locations.find_by!(name: "The Back Room")
      doorway = Location::Placement.ways(taproom)
      assert_not_empty doorway["location_connections"], "the taproom needs a way out for this to mean anything"

      kept = PIECES.flat_map do |name|
        ROWS.map do |index|
          item = taproom.items.build(id: 9000 + index, name: name, tier: "fixture")
          spot = Location::Placement.in_the_world(taproom, item)
          [ name, index, spot[:x], spot[:y] ]
        end
      end
      run = shared_run(taproom.box, back_room.box)
      assert_not_empty run
      assert_empty kept.select { |_, _, x, y| run.include?([ x, y ]) },
                   "a window or sill stands on a cell of the doorway to The Back Room"
    end
  end

  test "the doctor reports a window off an outside wall, and not the ones the world placed" do
    on_a_copy do
      story = WorldSeed::Loader.new(interior_document).load!
      taproom = story.locations.find_by!(name: "The Taproom")
      made = ->(name, x, y) { taproom.items.create!(name: name, description: "The #{name}.", tier: "fixture", holds: "nothing", bulk: "immovable", x: x, y: y) }

      placed = ROWS.first(10).map { |index| made.call("window", *Location::Placement.in_the_world(taproom, taproom.items.build(id: 9000 + index, name: "window")).values_at(:x, :y)) }
      assert_not_includes Story::Doctor.new(story).findings.map(&:code), :window_off_an_outside_wall

      middle = made.call("barred window", 3, 4)
      on_the_shared_wall = made.call("window", 6, 2)
      reported = Story::Doctor.new(story).findings.select { |found| found.code == :window_off_an_outside_wall }
      assert_equal [ middle, on_the_shared_wall ].map(&:id).sort, reported.map { |found| found.subject.id }.sort
      assert_empty placed.map(&:id) & reported.map { |found| found.subject.id }
    end
  end

  private

  def each_window_in(room, names: PIECES)
    names.each do |name|
      ROWS.each do |index|
        item = room.items.build(id: 9000 + index, name: name, tier: "fixture")
        yield name, Location::Placement.in_the_world(room, item)
      end
    end
  end

  # The cells of `box` along the wall it shares with `other`.
  def shared_run(box, other)
    cells = (box.x...(box.x + box.width)).to_a.product((box.y...(box.y + box.depth)).to_a)
    cells.select do |x, y|
      next_to = [ [ x + 1, y ], [ x - 1, y ], [ x, y + 1 ], [ x, y - 1 ] ]
      next_to.any? { |cx, cy| cx >= other.x && cx < other.x + other.width && cy >= other.y && cy < other.y + other.depth }
    end
  end

  def against?(box, wall, spot)
    case wall
    when Location::Box::NORTH then spot[:y] == box.y
    when Location::Box::SOUTH then spot[:y] == box.y + box.depth - 1
    when Location::Box::WEST then spot[:x] == box.x
    when Location::Box::EAST then spot[:x] == box.x + box.width - 1
    end
  end

  def on_a_copy(&)
    Dir.mktmpdir do |directory|
      file = File.join(directory, "windows.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      EngineSweep::Parity::InProcess.new(:rust).on_file(file, &)
    end
  end

  def interior_document
    WorldSeed.parse(File.read(Rails.root.join("test/fixtures/files/a-world-with-an-interior.yml")))
  end
end
