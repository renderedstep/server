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
# story, no model call.
#
# BEFORE THE ROOM LAYOUTS, because a town is the one room standing on its own
# that `Update::Steps::LayOutRooms` must not give a box: once its streets are
# laid out it is a place, and nothing is left for that step to read wrongly.
#
# IDEMPOTENT: a town laid out has streets, so a second run finds nothing.
class Update::Steps::LayOutTowns < Update::Step
  def self.key = :lay_out_towns
  def self.reason = "lay out every town's streets, square and lots before any of it is written"

  def call
    lines = stories.filter_map do |story|
      towns = Playthrough::RustEngine.lay_out_towns(story, dry_run: dry_run?)
      next if towns.empty?

      "#{story.title}: #{dry_run? ? "would lay out" : "laid out"} " \
        "#{towns.map { |town| "#{town.fetch("name")} (#{town.fetch("streets").size} streets, #{town.fetch("lots").size} lots)" }.join(", ")}"
    end

    report(changed: lines.any?, lines: lines)
  end
end
