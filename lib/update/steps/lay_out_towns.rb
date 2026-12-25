# LAY OUT EVERY TOWN NOBODY HAS LAID OUT YET.
#
# A place its world gives a `town:` (`Town`) is laid out by the engine as a
# whole before a word of it is written: its streets and square as rooms in
# the town's own plane, its ways in and the buildings it anchors moved onto
# them, and a lot on every frontage left (the engine's `town.rs`). The world
# loader leaves it to this step, because the engine's connection cannot see
# rows the loader's transaction has not committed (`WorldSeed::Loader#load_towns!`);
# a town this step has not reached is laid out the same, from the same seed,
# on the turn somebody first walks into it. The rule is the engine's, so the
# work is too: `Playthrough::RustEngine.lay_out_towns`, one transaction per
# story; a generated town is designed by one model call when this install has
# a model to ask, and drawn the one model-free shape when it has none.
#
# A PLANNED TOWN (`Town#planned?`) is laid out from its plan by the same
# call: its strips cut into stretches, each building stood on its plot's
# stretch, and each plot written back with its stretch and its lot. A
# building of it laid out before the plan was loaded is turned to its
# plot's frontage, which moves its rooms' boxes in its own plane; the
# engine answers which rooms moved, and each thing and person the world
# placed in one is placed again from the same seed
# (`Location::Placement.in_the_world`), so nothing is left outside its room.
# A game's own copy is placed again only when its spot fell outside the
# moved box: where a game set a thing down is that game's, and is kept when
# it can be.
#
# A ROOM THE WORLD HOLDS THAT A NAMED STRIP IS (`TownStrip#name`) is moved
# into the town's plane by the same call, its words kept, and the engine
# answers it apart (`adopted`). Its box is a new one in a new frame; the
# engine has already placed the world's things and people in it again, on
# the same seed, since a turn that lays the town out must leave nothing
# outside a room either; so here only a game's own copy its new box no longer
# holds is placed again, as for a turned building's room.
#
# BEFORE THE ROOM LAYOUTS, because a town is the one room standing on its own
# that `Update::Steps::LayOutRooms` must not give a box: once its streets are
# laid out it is a place, and nothing is left for that step to read wrongly.
#
# IDEMPOTENT: a town laid out has streets, so a second run finds nothing.
class Update::Steps::LayOutTowns < Update::Step
  def self.key = :lay_out_towns
  def self.reason = "lay out every town's streets, square and lots, or its designed plan, before any of it is written"

  def call
    lines = stories.filter_map do |story|
      towns = Playthrough::RustEngine.lay_out_towns(story, dry_run: dry_run?)
      next if towns.empty?

      moved = towns.flat_map { |town| town.fetch("moved", []) }
      adopted = towns.flat_map { |town| town.fetch("adopted", []) }
      replaced = dry_run? ? 0 : place_again(moved + adopted)
      rooms = [ ("#{adopted.size} held room(s) moved into their town" if adopted.any?),
                ("#{moved.size} room(s) turned to their frontage" if moved.any?) ].compact
      "#{story.title}: #{dry_run? ? "would lay out" : "laid out"} " \
        "#{towns.map { |town| "#{town.fetch("name")} (#{town.fetch("streets").size} streets, #{town.fetch("lots").size} lots)" }.join(", ")}" \
        "#{"; #{rooms.join("; ")}, #{replaced} spot(s) placed again" if rooms.any?}"
    end

    report(changed: lines.any?, lines: lines)
  end

  private

  # Every placed thing and person in the rooms that moved, placed again; how
  # many moved.
  def place_again(room_ids)
    Location.where(id: room_ids).order(:id).sum do |room|
      placed = ->(scope) { scope.where(location: room).where.not(x: nil).where.not(y: nil).order(:id).to_a }
      (placed.call(Item) + placed.call(Character)).count do |record|
        spot = spot_after(room, record)
        next false if spot == { x: record.x, y: record.y }

        record.update_columns(spot)
        true
      end
    end
  end

  # The world's row where the world rolls it; a game's own copy where it
  # stands, while the moved room still holds that cell.
  def spot_after(room, record)
    game_copy = record.is_a?(Item) && record.playthrough_id.present?
    return { x: record.x, y: record.y } if game_copy && room.box.contains?(Location::Spot.new(x: record.x, y: record.y))

    Location::Placement.in_the_world(room, record)
  end
end
