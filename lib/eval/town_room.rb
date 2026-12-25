# A ROOM OF A TOWN THE ENGINE LAYS OUT WHILE A CASE IS STAGED, named in a corpus
# by its town and its place in the layout: `Thornwick#0` is the first room of
# Thornwick the engine laid out -- its square, or its first street -- and
# `Thornwick#1` the second.
#
# WHY NOT ITS NAME. A town with no designed plan is laid out from its count
# when it is first walked into, and what that layout is, and what it calls its
# rooms, is the engine's: before stage 6 a grid of "Thornwick room 1" blocks,
# since then a drawn plan of "the square" and "the east way". A case that
# measures what the change does to such a town has to name the same room on
# both sides of it, and the only handle both sides share is the room's place
# in the layout (`Town#streets_laid_out`, in id order: the first is where the
# ways in arrive). So a world file that leaves its town unlaid is staged as
# it stands and the town laid out by whichever engine this checkout is built
# against (`Playthrough::RustEngine.lay_out_towns`), and the case's digest is
# the same on both sides.
#
# THE ENGINE LAYS OUT ON ITS OWN CONNECTION and sees only what is committed, so
# a stage that names a town room stands on a scratch copy of the database with
# the sweep's pinned ids (`Eval::Realization::Stage.open`,
# `Eval::Classifier::Stage.open`): committed, so the engine can see the world,
# and pinned, so the engine's dice -- seeded off row ids -- draw the same town
# on every rep and every machine.
#
# A STAGE IS OFFLINE, so the town is drawn without the map creator's call
# (`Playthrough::RustEngine.lay_out_towns`) and is the same town on every rep.
# `TOWN_MAP=live` on a paid bench stages the town the map creator designs
# instead: one more call a staged case, and a town that may differ by rep.
module Eval::TownRoom
  PATTERN = /\A(?<town>.+)#(?<index>\d+)\z/

  # WHETHER A STAGED TOWN IS DESIGNED BY THE MAP CREATOR (`TOWN_MAP=live`).
  def self.ask_map_creator? = ENV["TOWN_MAP"] == "live"

  # WHETHER `name` NAMES A TOWN ROOM rather than a room by its own name.
  def self.reference?(name) = PATTERN.match?(name.to_s)

  # WHETHER ANY OF `names` DOES, which is whether a stage has to stand on a file.
  def self.any?(names) = Array(names).flatten.compact.any? { |name| reference?(name) }

  # THE ROOM `name` NAMES IN `story`: a town room, laying the town out first if
  # nobody has, or the room of that name. Nil when there is none.
  def self.find(story, name)
    match = PATTERN.match(name.to_s) or return story.locations.find_by(name: name)

    town = story.locations.find_by(name: match[:town])&.town or return nil
    Playthrough::RustEngine.lay_out_towns(story, ask: ask_map_creator?) unless town.laid_out?
    town.reload.streets_laid_out.to_a[match[:index].to_i]
  end
end
