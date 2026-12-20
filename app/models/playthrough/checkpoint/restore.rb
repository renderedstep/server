# PUTTING A GAME BACK AT A CHECKPOINT: the game's rows made what they were
# after that turn, and the turns played since left standing as a dead branch.
#
# WHY IT EXISTS. The owner steers the Maker from inside a game, and a change to
# a room's words shows on the next arrival there. So a `done` from the Maker
# offers to go back: "from here" to the turn before the line was said, "from
# the door" to the turn before this room's arrival, from which walking back in
# narrates the changed room afresh; and the pane goes back to any turn. The
# owner's "rewind=checkpoint", 2026-12-13, and "go back to any turn" after it.
#
# WHAT IS WRITTEN BACK, from `Playthrough::Checkpoint#payload`, in one
# transaction under the game's lock:
#
# 1. Every row the engine updates in place (`Checkpoint::WRITTEN_BACK` and the
#    game's item copies) made what it was: a row that still exists is updated
#    by id, a row deleted since is inserted again with its old id, and a row
#    written since is deleted. Columns the schema has gained since the
#    checkpoint keep what they hold; columns it has lost are not written.
# 2. Every row the game only appends to (`Checkpoint::CUT_BACK` and the
#    world events carrying its id) written since the arrival deleted, by the
#    highest id the checkpoint marked. Ceasefires read blow ids, beats are the
#    arc's progress and visits decide whether a room is copied again on entry,
#    so all of them go: walking into a room first entered on the dead branch
#    copies its things and people afresh.
# 3. The story's clockwork wound back: each room's last visit, each mechanic's
#    last run, each scheduled event's firing, as the checkpoint read them. A
#    room born since was never visited on this line, so its last visit is
#    cleared.
# 4. The game pointed back: its room, its scene and whether it had ended.
# 5. Every later checkpoint of this game marked abandoned.
#
# THE DEAD BRANCH IS NOT DELETED, and that is the owner's ruling twice over:
# "keep the dead branches too" (2026-12-13), and the fork of 2026-09-07,
# chosen over a rewind *because a verdict references the exact scene it
# judged* (`Story::Snapshot`). Scenes and their cast and interactions, the
# owner's verdicts and kept paragraphs, the submissions and the lines to the
# Maker all stay exactly where they are (`Checkpoint::LEFT_STANDING`). The
# scene chain is walked back from the game's current scene, so once that
# pointer moves the abandoned turns fall out of the log, the story so far and
# what a person remembers (the engine's `memory.rs` reads the chain), and stay
# reachable by id. A checkpoint on the dead branch is not offered again: the
# branch is re-entered forward by playing, never by pointer.
#
# REFUSED, having written nothing (`Refused#reason`, one of `REFUSALS`):
# another game's checkpoint, a turn still in hand or saved to be resumed (it
# would be played against rows it never saw), a checkpoint on a dead branch,
# and a payload this version cannot read.
#
# THE WORLD IS NOT TOUCHED. Rooms realized since, their exits, the people
# they were born with and the world file's words all stay: "the world stays
# fixed; time still moves". So a game put back after the Maker changed a room
# stands in the changed world.
#
# THE WORLD CLOCK IS NOT WOUND BACK, and cannot be from here. The engine's
# clock is the latest scene of the story, dead branches included, so a
# mechanic or a scheduled event would catch up the whole gap on the next turn.
# The Marked world has neither; the engine change that skips dead branches is
# stage 5 of the Maker plan, due before its first mechanic.
#
# NO MODEL, NO NETWORK, NO ENGINE CALL. A restore plays nothing.
class Playthrough::Checkpoint::Restore
  REFUSALS = {
    another_game: "That checkpoint belongs to another game.",
    turn_in_hand: "A turn is still being played. Go back once it has been told.",
    abandoned: "That checkpoint is on a branch this game has left. Play forward to reach it again.",
    unreadable: "That checkpoint was kept in a shape this version cannot read back."
  }.freeze

  # A restore that wrote nothing, and why, in the words the player reads.
  class Refused < StandardError
    attr_reader :reason

    def initialize(reason)
      @reason = reason
      super(REFUSALS.fetch(reason))
    end
  end

  attr_reader :playthrough, :checkpoint

  # Puts `playthrough` back at `checkpoint` and answers the game, reloaded.
  # Raises `Refused`.
  def self.restore!(playthrough, checkpoint) = new(playthrough, checkpoint).restore!

  def initialize(playthrough, checkpoint)
    @playthrough = playthrough
    @checkpoint = checkpoint
  end

  def restore!
    GameLock.synchronize("playthrough", playthrough.id) do
      playthrough.reload
      checkpoint.reload
      refusal = refusal_reason
      raise Refused, refusal if refusal

      ApplicationRecord.transaction do
        # Rows go and come back in an order no foreign key was written for;
        # they are checked once, as the transaction commits.
        connection.execute("PRAGMA defer_foreign_keys = ON")
        write_back!
        cut_back!
        wind_back_the_clockwork!
        point_back!
        abandon_what_came_after!
      end
    end
    playthrough.reload
  end

  private

  def connection = ApplicationRecord.connection
  def payload = checkpoint.payload
  def game_id = Integer(playthrough.id)

  def refusal_reason
    return :another_game unless checkpoint.playthrough_id == playthrough.id
    return :unreadable unless payload.is_a?(Hash) && payload["version"] == Playthrough::Checkpoint::VERSION
    # A legacy payload cannot silently restore only half an opted-in game.
    # Profile is frozen; restore neither upgrades nor downgrades it.
    stood = payload["playthrough"]
    return :unreadable unless stood.is_a?(Hash) && stood["perception_profile"] == playthrough.perception_profile
    return :unreadable if playthrough.perception_profile && stood["perception_state"].nil?
    return :abandoned if checkpoint.abandoned?

    :turn_in_hand if Playthrough::Command.resume_target(playthrough)
  end

  # THE RAW WRITES ARE AREL, NOT STRINGS: a table name comes from the
  # checkpoint's own constants and a value is the raw column value the
  # checkpoint read, and each is quoted by a node, so no SQL here is built by
  # interpolation.
  def write_back!
    (Playthrough::Checkpoint::WRITTEN_BACK + [ Playthrough::Checkpoint::ITEMS ]).each do |table|
      rows = payload.fetch("rows").fetch(table)
      kept = rows.map { |row| Integer(row.fetch("id")) }
      arel = Arel::Table.new(table)
      gone = arel[:playthrough_id].eq(game_id)
      gone = gone.and(arel[:id].not_in(kept)) if kept.any?
      connection.delete(Arel::DeleteManager.new.from(arel).where(gone))

      standing = kept.any? ? connection.select_values(arel.project(arel[:id]).where(arel[:id].in(kept))).map(&:to_i) : []
      rows.each { |row| put_back!(arel, row, standing.include?(Integer(row.fetch("id")))) }
    end
  end

  # One row as it was stored: written over the row that has its id, or
  # inserted with it. Never deleted and inserted again, which would set off
  # every `ON DELETE CASCADE` hanging from it.
  def put_back!(arel, row, standing)
    columns = row.keys & connection.columns(arel.name).map(&:name)
    if standing
      sets = (columns - [ "id" ]).map { |column| [ arel[column], row[column] ] }
      connection.update(Arel::UpdateManager.new.table(arel).set(sets).where(arel[:id].eq(Integer(row.fetch("id")))))
    else
      connection.insert(Arel::InsertManager.new.tap { |insert| insert.insert(columns.map { |column| [ arel[column], row[column] ] }) })
    end
  end

  def cut_back!
    marks = payload.fetch("marks")
    events = WorldEvent.where(playthrough_id: game_id).where("id > ?", marks.fetch(Playthrough::Checkpoint::WORLD_EVENTS))
    links = Arel::Table.new(:locations_world_events)
    connection.delete(Arel::DeleteManager.new.from(links).where(links[:world_event_id].in(events.select(:id).arel)))
    events.delete_all

    Playthrough::Checkpoint::CUT_BACK.each do |table|
      arel = Arel::Table.new(table)
      after = arel[:playthrough_id].eq(game_id).and(arel[:id].gt(Integer(marks.fetch(table))))
      connection.delete(Arel::DeleteManager.new.from(arel).where(after))
    end
  end

  def wind_back_the_clockwork!
    progress = payload.fetch("progress")
    rooms = progress.fetch("locations")
    wind!(Location, :last_protagonist_visit, rooms)
    Location.where(story_id: playthrough.story_id).where.not(id: rooms.keys.map(&:to_i))
            .update_all(last_protagonist_visit: nil)
    wind!(WorldMechanic, :last_run_at, progress.fetch("world_mechanics"))
    wind!(WorldEvent, :fired_at, progress.fetch("world_events"))
  end

  # Each row's one column put back as the checkpoint read it, raw.
  def wind!(model, column, values)
    arel = model.arel_table
    values.each do |id, value|
      connection.update(Arel::UpdateManager.new.table(arel).set([ [ arel[column], value ] ]).where(arel[:id].eq(Integer(id))))
    end
  end

  def point_back!
    arel = Playthrough.arel_table
    sets = checkpoint.stood.slice(*Playthrough::Checkpoint::PLAYTHROUGH_COLUMNS).map { |column, value| [ arel[column], value ] }
    connection.update(Arel::UpdateManager.new.table(arel).set(sets).where(arel[:id].eq(game_id)))
  end

  def abandon_what_came_after!
    playthrough.checkpoints.where("id > ?", checkpoint.id).where(abandoned_at: nil)
               .update_all(abandoned_at: Time.current, updated_at: Time.current)
  end
end
