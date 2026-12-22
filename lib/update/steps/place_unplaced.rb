# GIVE EVERY WORLD THING AND PERSON A LAID-OUT ROOM HOLDS A SPOT, BY FOOTPRINT.
#
# A thing takes up floor now: a person one pace by one, a thing what its
# world file set (`items.footprint_width`, `.depth`) or what the engine's
# kits table gives its piece (a table two paces by one), and the world puts
# each where its whole footprint is clear of everything else standing there
# (`Location::Placement.in_the_world`, the engine's `spot::fit`). A room that
# had its box before anything in it was placed -- a world file that gave the
# kitchen its size and its things none -- holds rows with no spot, and the
# map has nowhere to draw them. This is where they get one: each world thing
# loose on the floor and each person in it but the protagonist, things first
# and then people, each in id order and each clear of what was placed before
# it, on the same seed the world places it with. A game's own copy of such a
# thing that has no spot either takes the spot its world row now has, since
# a copy stands where the thing it copies stands until the game moves it.
#
# NOTHING THAT HAS A SPOT MOVES: re-placing what is already somewhere is not
# this step's, so a game that set a thing down keeps it where it lies. The
# rule is the engine's, so the work is too: `Playthrough::RustEngine.place_unplaced`,
# one transaction per story, no model call, and no model is told a spot.
#
# AFTER THE ROOM LAYOUTS, so a room given its box there is not placed twice;
# BEFORE THE SAFE REPAIRS AND THE DOCTOR, so they read the placed world.
#
# IDEMPOTENT: everything it places has a spot, so a second run finds nothing.
class Update::Steps::PlaceUnplaced < Update::Step
  def self.key = :place_unplaced
  def self.reason = "give every world thing and person in a laid-out room a spot, by the floor it takes up"

  def call
    lines = stories.filter_map do |story|
      rooms = Playthrough::RustEngine.place_unplaced(story, dry_run: dry_run?)
      next if rooms.empty?

      counted = ->(key) { rooms.sum { |room| room.fetch(key).size } }
      "#{story.title}: #{dry_run? ? "would place" : "placed"} #{counted.call("items")} thing(s), " \
        "#{counted.call("people")} person(s) and #{counted.call("copies")} game copy(ies) in " \
        "#{rooms.map { |room| room.fetch("name") }.join(", ")}"
    end

    report(changed: lines.any?, lines: lines)
  end
end
