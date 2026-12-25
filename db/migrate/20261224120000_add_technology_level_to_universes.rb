# HOW FAR A WORLD'S MAKING HAS COME, where its world file says
# (`Universe::TECHNOLOGY_LEVELS`, the engine's closed `technologies` list):
# a kit leaves out what a world below a thing's need cannot make
# (`Item::Kit.fits?`).
#
# ADDITIVE AND NULLABLE: no existing row changes, and a world that names none
# is stocked from the whole table as it always was. The engine reads it where
# it is there and opens a database without it (`store::OPTIONAL_COLUMNS`).
class AddTechnologyLevelToUniverses < ActiveRecord::Migration[8.1]
  def change
    add_column :universes, :technology_level, :string
  end
end
