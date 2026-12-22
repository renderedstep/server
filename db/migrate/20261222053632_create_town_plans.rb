# A TOWN'S DESIGNED PLAN: its strips (the streets, squares and yards, each a
# rectangle in the town's own plane) and its plots (the ground a building
# stands on along a strip, the side it stands on and the cell its door opens
# from). A world file gives them under `town: plan:` (`WorldSeed::Loader`);
# the engine lays the town out from them (`town::lay_out_plan`), cutting each
# strip into stretches, and writes back which stretch each plot fronts and
# the lot it dealt onto a plot that names no building.
#
# ADDITIVE: two new tables, and no existing row changes. A town with no strip
# has no plan and is laid out from its count, as before.
#
# THE DECLARATION IS THE ENGINE'S: its store holds every fact of both tables
# as declared here (`store::OPTIONAL_SHAPES`), and refuses a database whose
# tables say anything else. The version is the generator's.
class CreateTownPlans < ActiveRecord::Migration[8.1]
  def change
    create_table :town_strips do |t|
      t.references :town, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.integer :position, null: false
      t.string :kind, null: false
      t.integer :x, null: false
      t.integer :y, null: false
      t.integer :width, null: false
      t.integer :depth, null: false
      t.timestamps
    end
    add_index :town_strips, %i[town_id position], unique: true

    create_table :plots do |t|
      t.references :town, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.integer :position, null: false
      t.integer :strip, null: false
      t.string :side, null: false
      t.integer :x, null: false
      t.integer :y, null: false
      t.integer :width, null: false
      t.integer :depth, null: false
      t.integer :door_x, null: false
      t.integer :door_y, null: false
      t.string :kind
      t.references :building, foreign_key: { to_table: :locations, on_delete: :nullify }, index: { unique: true }
      t.references :street, foreign_key: { to_table: :locations, on_delete: :nullify }
      t.timestamps
    end
    add_index :plots, %i[town_id position], unique: true
  end
end
