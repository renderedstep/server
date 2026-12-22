# A STRIP OF A TOWN'S DESIGNED PLAN: a street, a square or a yard, as a
# rectangle in the town's own plane with a kind from `location/kind.yml`.
# The engine lays each strip out as rooms of the town (`town::lay_out_plan`),
# cutting one longer than its `town::LONGEST_STRETCH` into stretches end to
# end, so a strip is the design and its stretches are the rooms; nothing
# here is a room, and nothing a model is told reads it.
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

  # ITS RECTANGLE, on the town's ground storey.
  def box = Location::Box.new(x: x, y: y, z: 0, width: width, depth: depth)
end
