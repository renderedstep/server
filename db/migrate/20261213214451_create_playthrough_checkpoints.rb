# A CHECKPOINT, taken at every arrival: one game's rows as they stood when the
# party walked into a room. See `Playthrough::Checkpoint`.
#
# NO FOREIGN KEY, ON PURPOSE. The engine opens a database at a newer schema
# only when nothing it reads or writes has changed shape, and a foreign key
# INTO a table it touches (`playthroughs`, `scenes`, `locations`) is a change
# to that table's shape as it sees it. So the three ids are plain integers, as
# `playthrough_maker_lines`' are, and the engine is not asked to change for a
# table it never reads; `Playthrough#checkpoints` takes the rows with the game.
#
# No backfill: a checkpoint is the game as it stood at a moment, and a moment
# already played past cannot be read back.
class CreatePlaythroughCheckpoints < ActiveRecord::Migration[8.1]
  def change
    create_table :playthrough_checkpoints do |t|
      t.integer :playthrough_id, null: false
      t.integer :location_id, null: false
      t.integer :scene_id
      t.datetime :story_timestamp
      t.json :payload, null: false
      t.timestamps
    end
    add_index :playthrough_checkpoints, %i[playthrough_id id], name: "index_playthrough_checkpoints_on_playthrough"
  end
end
