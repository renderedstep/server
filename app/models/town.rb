# A TOWN: A PLACE ITS WORLD GIVES A STREET COUNT AND, IF IT LIKES, A SQUARE,
# laid out by the engine as a whole before a word of it is written (the
# engine's `town.rs`), always from a PLAN (`#planned?`): strips (`TownStrip`)
# and plots (`Plot`) in the town's own plane. The one reader lays out every
# plan alike: each strip nobody named cut into stretches no longer than
# `LONGEST_STRETCH` and a named one laid out whole under its name, every
# shared wall opened, up to `DESIGNED_MAX_EXITS` doorways a stretch, every
# way into the town landing on the first strip with a doorway free, each
# building stood on its plot's stretch, and a LOT -- a building stub of a
# kind from the engine's `data/location/town.yml`, laid out when somebody
# walks in -- dealt onto each plot that names no building.
#
# A DESIGNED PLAN is the world file's (`town: plan:`). A town with none is
# given one: the engine DRAWS it from the count, the town's seed and the
# real widths of `data/location/size.yml` (`town_generator.rs`) -- a square
# or a high street, side streets and yards off it, plots along them, each
# strip named by its side of the square -- and writes it to these same rows
# before it reads it, so from then on the town is planned and the doctor,
# the map and the exporter read it as they read a designed one. The count is
# then the plan's: `streets` is its strips that are not a square, and
# `square` whether its first strip is one (`Story::Doctor` reads the row
# against the plan). A plan is coordinates, never behaviour.
#
# LAID OUT ONCE, and then left alone -- VISION principle 7. Either the world's
# post-pull step lays it out (`Update::Steps::LayOutTowns`), or the engine
# does on the turn somebody first walks into the town place; both draw the
# same plan from the same seed. A town laid out before the engine drew plans
# has rooms and no strips, and is never drawn or laid out again. The town
# place itself is never written and never sent to a model: nothing describes
# it but its streets.
#
# A WORLD SUPPLIES PARAMETERS, NEVER BEHAVIOUR (AGENTS.md). This row is the
# two numbers the drawing reads, or the plan the world drew itself.
#
# WHO WRITES IT: `WorldSeed::Loader`, from a location's `town:` key, and
# nothing else. `WorldSeed::Exporter` writes the key back.
class Town < ApplicationRecord
  # THE MOST STREETS A TOWN IS LAID OUT WITH, the engine's
  # `town::MOST_STREETS`: a larger count is read as this many.
  MOST_STREETS = 100

  # THE SORTS A TOWN'S ROOMS ARE (`location/kind.yml`), the engine's
  # `town::STREET` and `town::SQUARE`. The square, when there is one, is the
  # first room, where the ways in arrive.
  STREET = "street".freeze
  SQUARE = "square".freeze

  # THE MOST DOORWAYS A STRETCH OF A PLANNED TOWN IS GIVEN, the engine's
  # `town::DESIGNED_MAX_EXITS`: its plots' doors as well as its ways to the
  # stretches around it. A plan the engine draws is held to it too; only a
  # town laid out before the engine drew plans keeps
  # `Location::ExitsSchema::MAX_EXITS`.
  DESIGNED_MAX_EXITS = 12

  # THE LONGEST A STRETCH OF A PLANNED TOWN'S STRIP RUNS, in paces, the
  # engine's `town::LONGEST_STRETCH`: a longer strip nobody named is cut end
  # to end. A named strip is one room however long it runs.
  LONGEST_STRETCH = 40

  belongs_to :location, inverse_of: :town
  # ITS PLAN (`#planned?`): the world file's (`town: plan:`), or the one the
  # engine drew from the count and kept here as it laid the town out.
  has_many :strips, -> { order(:position) }, class_name: "TownStrip", dependent: :delete_all, inverse_of: :town
  has_many :plots, -> { order(:position) }, dependent: :delete_all, inverse_of: :town

  validates :location_id, uniqueness: true
  validates :streets, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :square, inclusion: { in: [ true, false ] }

  # HOW MANY ROOMS A TOWN IS DRAWN WITH: its streets, at most `MOST_STREETS`,
  # and its square; at least one. The engine draws that many strips and names
  # every one, so each is one room. The engine's `town::room_count`, so a count
  # outside the validation above (a row raw SQL wrote) is read as the engine
  # reads it.
  def self.room_count(streets, square:) = (streets.to_i.clamp(0, MOST_STREETS) + (square ? 1 : 0)).clamp(1, nil)

  # THE MOST DOORWAYS A TOWN OF `rooms` ROOMS CAN EVER GIVE ITS WAYS IN AND
  # ITS BUILDINGS. The plan the engine draws gives every room
  # `DESIGNED_MAX_EXITS`, and joins the rooms by at least the `rooms - 1`
  # doorways that reach every one, each of which takes one from each end; a
  # wall more shared only takes more. So no drawing of the town fronts more
  # than this, and a town asked to front more leaves some on the town place
  # (`Story::Doctor`).
  def self.most_frontages(rooms) = (rooms * DESIGNED_MAX_EXITS) - (2 * (rooms - 1))

  # WHICH SIDE OF A TOWN'S STREET THE BUILDING `building_id` FRONTS IT ON: one
  # of `open`, the sides of the street no other street of the town opens onto,
  # or any of the four when there is none, drawn on the building's own row
  # (`Roll::FRONTAGE_SIDE`). Worked out on every read and never kept, so the
  # street is told the same side however often it is read, before and after
  # the building is laid out. The engine's `town::frontage_side`.
  #
  # A BUILDING ON A PLOT of its town's designed plan fronts it on the plot's
  # side, which is never rolled (`Plot`; the engine's `plan::front`).
  def self.frontage_side(story_id, building_id, open)
    plotted = Plot.where(building_id: building_id).pick(:side)
    return plotted if plotted.in?(Location::Box::WALLS)

    sides = open.presence || Location::Box::WALLS
    Roll.one_of(sides, rng: Roll.generator(story: story_id, sequence: building_id, kind: Roll::FRONTAGE_SIDE))
  end

  # WHETHER `location` IS A BUILDING a town's street can front: a place (a
  # footprint and no box) that is neither a floor nor a town. The engine's
  # `town::is_building`.
  def self.building?(location) = location.place? && location.floor.nil? && location.town.nil?

  # THE BUILDING `location` IS, OR IS A ROOM OF, or nil: what stands on a
  # town's street when a doorway from the street leads to it, before and
  # after the building is laid out. The engine's `town::building_of`.
  def self.building_of(location)
    return location if building?(location)
    return nil unless location.placed? && location.parent_location

    building?(location.parent_location) ? location.parent_location : nil
  end

  def rooms = self.class.room_count(streets, square: square)

  # WHETHER THE WORLD GAVE IT A DESIGNED PLAN: any strip. The engine's
  # `town::designed_plan` is none otherwise.
  def planned? = strips.any?

  # THE MOST DOORWAYS ONE ROOM OF IT IS GIVEN, by how it is laid out.
  def door_cap = planned? ? DESIGNED_MAX_EXITS : Location::ExitsSchema::MAX_EXITS

  # THE MOST DOORWAYS `room` IS EVER LAID OUT WITH: a stretch of a planned
  # town's, `DESIGNED_MAX_EXITS`; every other room's,
  # `Location::ExitsSchema::MAX_EXITS`.
  def self.door_cap_of(room)
    town = room.parent_location&.town
    town && room.box ? town.door_cap : Location::ExitsSchema::MAX_EXITS
  end

  # WHETHER THE TOWN HAS BEEN LAID OUT: any room of it with a box. Its
  # buildings are places inside it with no box of their own, so they never
  # count. The engine's `turn::town::laid_out`.
  def laid_out? = location.child_locations.with_a_box.exists?

  # ITS STREETS AND SQUARE, first to last: the rooms of it with a box.
  def streets_laid_out = location.child_locations.with_a_box.order(:id)
end
