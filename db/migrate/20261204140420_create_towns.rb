# A TOWN: a place its world gives a street count and whether it has a square,
# which the engine lays out as streets and a square in the town's own plane
# before a word of it is written (renderedstep/engine's `town.rs`). A world
# file names one with `town:` (`WorldSeed::Loader`); where a place has no row
# it plays as it always did, so every stored story plays as before.
#
# THE DECLARATION IS THE ENGINE'S: its store holds every fact of the table as
# declared here (`store::OPTIONAL_SHAPES`), and refuses a database whose
# `towns` table says anything else. The version is the generator's.
class CreateTowns < ActiveRecord::Migration[8.1]
  def change
    create_table :towns do |t|
      t.references :location, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.integer :streets, null: false
      t.boolean :square, null: false, default: false
      t.timestamps
    end
  end
end
