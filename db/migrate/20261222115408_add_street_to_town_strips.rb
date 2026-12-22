# THE STREET A NAMED STRIP IS A STRETCH OF (`TownStrip#street`): a designer
# who cuts one street into several named strips ("Low Row, by the fields")
# gives each the street they share ("Low Row"), and the engine names the lots
# along them on it -- "the third house on Low Row" -- counted along the whole
# street (the engine's `town::street_lot_names`).
#
# ADDITIVE AND NULLABLE: a strip with no street counts its lots on its own
# name, and a strip with neither on the town's count, so no existing row
# changes; a town already laid out keeps the names its lots were dealt. The
# engine reads the column where it is there and opens a database without it
# (`store::OPTIONAL_COLUMNS`). The version is the generator's.
class AddStreetToTownStrips < ActiveRecord::Migration[8.1]
  def change
    add_column :town_strips, :street, :string
  end
end
