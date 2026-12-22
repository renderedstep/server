# THE NAME A DESIGNER GIVES A STRIP OF A TOWN'S PLAN (`TownStrip#name`): the
# street, square or yard is then laid out as one room under that name rather
# than cut into stretches the room writer names, and a name the world already
# holds as a room standing on its own is that room, moved into the town's
# plane (the engine's `turn::town`, `town::Strip`).
#
# ADDITIVE AND NULLABLE: a strip with no name is laid out as before, so no
# existing row changes. The engine reads the column where it is there and
# opens a database without it (`store::OPTIONAL_COLUMNS`). The version is the
# generator's.
class AddNameToTownStrips < ActiveRecord::Migration[8.1]
  def change
    add_column :town_strips, :name, :string
  end
end
