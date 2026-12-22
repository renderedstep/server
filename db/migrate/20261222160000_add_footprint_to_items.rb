# THE FLOOR A THING TAKES UP, where its world file says (`Item#footprint`):
# a width west to east and a depth north to south, in paces. A thing with
# neither takes what the engine's closed kits table gives its piece, or one
# pace by one, as a person does (the engine's `footprint.rs`); so a world
# file sets one only on a thing of its own the table does not know, such as
# a box bed.
#
# ADDITIVE AND NULLABLE, both or neither: no existing row changes, and a
# game's copy brings them along like any other fact about the thing. The
# engine reads them where they are there and opens a database without them
# (`store::OPTIONAL_COLUMNS`).
class AddFootprintToItems < ActiveRecord::Migration[8.1]
  def change
    add_column :items, :footprint_width, :integer
    add_column :items, :footprint_depth, :integer
  end
end
