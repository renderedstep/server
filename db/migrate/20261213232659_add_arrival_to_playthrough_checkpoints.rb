# WHETHER A CHECKPOINT WAS TAKEN ON ARRIVING IN A ROOM. A checkpoint is now
# taken after every turn, not only after the line that walked into a room, and
# the Maker pane labels an arrival by its room and "From the door" goes back to
# one (`Playthrough::Checkpoint`). Every checkpoint written before this column
# was taken at an arrival -- the opening or a line that moved the party -- so
# every existing row is one, and the backfill says so.
class AddArrivalToPlaythroughCheckpoints < ActiveRecord::Migration[8.1]
  def up
    add_column :playthrough_checkpoints, :arrival, :boolean, default: false, null: false
    execute "UPDATE playthrough_checkpoints SET arrival = 1"
  end

  def down
    remove_column :playthrough_checkpoints, :arrival
  end
end
