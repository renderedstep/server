# A PLOT OF A TOWN'S DESIGNED PLAN: the ground a building stands on along a
# strip (`TownStrip`, by its `position`), the side of the strip it stands on,
# and the cell of its frontage wall its door opens from -- all in the town's
# own plane. The engine's `town::Plot`, read by `town::designed_plan`.
#
# A BUILDING HAS NO POSITION OF ITS OWN, and a plot is why it does not need
# one. A building is a footprint with no box (`Location::Box` header,
# `Town.building?`); giving it a box would make every reader take it for a
# room. So where it stands is this row, and its own rooms stay in its own
# plane. The engine reads the plot for the side a street is told the
# building fronts it on (`plan::front`, never rolled) and for the wall its
# entry stands against when it is laid out (`interior::face`).
#
# A PLOT NAMES A BUILDING THE WORLD SEEDS, OR A KIND, OR NEITHER. One that
# names no building is dealt a lot when the town is laid out -- of its kind,
# or of a kind drawn from the engine's `location/town.yml` -- and the engine
# then writes the lot it dealt into `building_id`, and into `street_id` the
# stretch the plot fronts, the stretch of its strip nearest its door.
#
# WHO WRITES IT: `WorldSeed::Loader`, from a town's `plan: plots:`; the
# engine, once, writing back `street_id` and a lot's `building_id`.
# `Story::Doctor` holds each plot to the reader (`#plan_findings`).
class Plot < ApplicationRecord
  belongs_to :town, inverse_of: :plots
  belongs_to :building, class_name: "Location", optional: true
  belongs_to :street, class_name: "Location", optional: true

  validates :position, numericality: { only_integer: true, greater_than_or_equal_to: 0 },
                       uniqueness: { scope: :town_id }
  validates :strip, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :side, inclusion: { in: Location::Box::WALLS }
  validates :kind, inclusion: { in: Location::Kind::BUILDINGS }, allow_nil: true
  validates :x, :y, :door_x, :door_y, numericality: { only_integer: true }
  validates :width, :depth, numericality: { only_integer: true, greater_than: 0 }
  validates :building_id, uniqueness: true, allow_nil: true

  # THE WALL FACING `side`: the building's wall that fronts a street it
  # stands `side` of. The engine's `town::facing`.
  def self.facing(side)
    { Location::Box::NORTH => Location::Box::SOUTH, Location::Box::SOUTH => Location::Box::NORTH,
      Location::Box::EAST => Location::Box::WEST, Location::Box::WEST => Location::Box::EAST }.fetch(side)
  end

  # ITS RECTANGLE, on the town's ground storey.
  def box = Location::Box.new(x: x, y: y, z: 0, width: width, depth: depth)

  # THE CELL ITS DOOR OPENS FROM, in the town's plane.
  def door = Location::Spot.new(x: door_x, y: door_y)

  # THE STRIP IT FRONTS, or nil when the plan holds none at its `strip`.
  def strip_row = town.strips.detect { |candidate| candidate.position == strip }

  # THE WALL OF THE BUILDING THAT FRONTS THE STREET.
  def frontage_wall = self.class.facing(side)

  # WHETHER IT STANDS `side` OF ITS STRIP, sharing the wall a door could open
  # in: the strip is across its frontage wall.
  def touches_its_strip?
    strip = strip_row
    !strip.nil? && box.wall_towards(strip.box) == frontage_wall
  end

  # WHETHER ITS DOOR CELL IS ON THE EDGE IT SHARES WITH ITS STRIP: inside the
  # plot, in the row or column of cells against its frontage wall, and
  # along the run of that wall the strip shares.
  def door_on_the_shared_edge?
    strip = strip_row
    return false if strip.nil? || !box.contains?(door)

    wall = box.shared_wall(strip.box)
    return false if wall.nil?

    axis, _at, from, to = wall
    along = axis == :y ? door_x : door_y
    on_the_frontage_wall? && along >= from && along < to
  end

  private

  # Whether the door cell is in the row or column of cells against the
  # frontage wall.
  def on_the_frontage_wall?
    case frontage_wall
    when Location::Box::NORTH then door_y == y
    when Location::Box::SOUTH then door_y == y + depth - 1
    when Location::Box::WEST then door_x == x
    else door_x == x + width - 1
    end
  end
end
