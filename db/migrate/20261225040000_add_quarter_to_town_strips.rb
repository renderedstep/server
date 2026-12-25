# THE QUARTER A GENERATED STRIP LIES IN (`TownStrip#quarter`): the model call
# that decides a generated town (the engine's `map_creator`) names up to four
# quarters, each with its trade and where it lies, and the engine draws each
# strip into one -- "the dyers' quarter" -- and deals its lots from that
# quarter's trades. Kept now so the room writer can be told it later.
#
# ADDITIVE AND NULLABLE: a designed strip, or a town drawn with no answer,
# has none, and a town already laid out keeps what it has. The engine writes
# the column only where it is there (`town::keep_plan`).
class AddQuarterToTownStrips < ActiveRecord::Migration[8.1]
  def change
    add_column :town_strips, :quarter, :string
  end
end
