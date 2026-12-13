# WHEN A CHECKPOINT FELL ONTO A DEAD BRANCH: the moment a restore took its game
# back past it. Null on every checkpoint still on the game's own line, which is
# every checkpoint until the first restore, so nothing is backfilled. A game is
# put back only onto its own line; a dead branch is re-entered forward by
# playing, never by pointer (`Playthrough::Checkpoint::Restore`).
class AddAbandonedAtToPlaythroughCheckpoints < ActiveRecord::Migration[8.1]
  def change
    add_column :playthrough_checkpoints, :abandoned_at, :datetime
  end
end
