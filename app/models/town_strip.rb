# A STRIP OF A TOWN'S DESIGNED PLAN: a street, a square or a yard, as a
# rectangle in the town's own plane with a kind from `location/kind.yml`.
# The engine lays each strip out as rooms of the town (`town::lay_out_plan`),
# cutting one longer than its `town::LONGEST_STRETCH` into stretches end to
# end, so a strip is the design and its stretches are the rooms; nothing
# here is a room, and nothing a model is told reads it but its name.
#
# A NAMED STRIP IS ONE ROOM UNDER ITS NAME (`#name`), never cut: the designer
# drew that room and named it, so the reader lays it out whole and the room
# writer never renames it. A name that is a room the world already holds
# standing on its own (the Pit-Head of a mining town) makes the strip that
# room: the engine moves it into the town's plane with its words kept
# (`turn::town::adoptable`) rather than making a second one. A name is one
# room, so two strips of a plan never share one (`Town::Plan`).
#
# A NAMED STRIP'S LOTS ARE NAMED ON ITS STREET (`#street`): a street the
# designer cut into several named strips ("Low Row, by the fields") gives
# each the street they share ("Low Row"), and the engine counts the lots
# along all of them on it -- "the third house on Low Row" -- in the order the
# plan lists its plots (`town::street_lot_names`). A named strip with no
# street is its own; the lots of a strip with neither keep the town's count.
# A street is words a lot's name ends in, so it holds no comma
# (`Location::RoomName`), and several strips share one.
#
# WHO WRITES IT: `WorldSeed::Loader`, from a town's `plan: strips:`, and
# nothing else. `WorldSeed::Exporter` writes it back. A town with no strip
# has no plan and is laid out from its count (`Town`).
class TownStrip < ApplicationRecord
  belongs_to :town, inverse_of: :strips

  validates :position, numericality: { only_integer: true, greater_than_or_equal_to: 0 },
                       uniqueness: { scope: :town_id }
  validates :kind, inclusion: { in: Location::Kind::KINDS }
  validates :x, :y, numericality: { only_integer: true }
  validates :width, :depth, numericality: { only_integer: true, greater_than: 0 }
  validates :name, length: { maximum: Location::RoomName::LIMIT - 1 }, allow_nil: true
  validates :street, length: { maximum: Location::RoomName::LIMIT - 1 }, allow_nil: true
  validates :street, format: { without: /,/, message: "holds no comma" }, allow_nil: true

  # ITS RECTANGLE, on the town's ground storey.
  def box = Location::Box.new(x: x, y: y, z: 0, width: width, depth: depth)
end
