# ONE GAME AS IT STOOD AFTER A TURN, kept so the game can be put back there.
#
# WHY IT EXISTS. The owner steers the Maker from inside a game, and a change to
# the world shows from the next arrival. So every arrival is a place the game
# can be taken back to (the owner's "rewind=checkpoint", 2026-12-13), and so
# is every other turn (the owner's "take a checkpoint at every turn, not just
# every arrival, so I can go back to any turn", 2026-12-13). This is the
# record; the restore that reads it is a writer of its own.
#
# A ROW AND NOT A PACKAGE. The engine holds nothing between turns: a turn loads
# the tables it touches, plays, and writes rows back. So a game at a moment is
# entirely rows, and a checkpoint is the part of them a later turn can change:
#
#   payload["playthrough"]  where the game stood: its room, its scene, whether
#                           it had ended.
#   payload["rows"]         every row of this game the engine UPDATES IN PLACE,
#                           whole and as stored (`WRITTEN_BACK`, and the game's
#                           item copies). Deleting newer rows cannot put hit
#                           points back, so these are copied.
#   payload["marks"]        the highest id of each table this game only APPENDS
#                           to (`CUT_BACK`, the item copies, the world events),
#                           read across the whole table. A row of this game with
#                           a higher id was written after the checkpoint.
#   payload["progress"]     the story's clockwork as the game left it: each
#                           room's last visit, each mechanic's last run, each
#                           scheduled event's firing.
#
# WHICH TABLES ARE THIS GAME'S is `Playthrough::SqlitePackage::PLAYTHROUGH_TABLES`,
# the package's closed list, and every table on it is sorted into exactly one
# of the three lists below, so the two can never disagree about what a game's
# state is: a table added to the package and not sorted here fails
# `Playthrough::CheckpointTest`. Which tables the engine updates in place was
# read off the engine at the pin: the vitals' hit points, the people's
# standing, an ending's refusal. A scene id stamped on a blow, a toll or an
# act inside the turn that wrote it is not an update across turns; a toll's
# doorway re-pointed when a door moves is the world's, which a restore leaves
# alone.
#
# LEFT STANDING is the dead branch's: the submissions, the owner's verdicts
# and kept paragraphs, and these checkpoints. A restore moves the scene chain's
# head back and leaves every one of them where it is (the owner's "keep the
# dead branches too", 2026-12-13).
#
# TAKEN AFTER EVERY TURN. After every line the engine is handed and plays
# without an error, `Playthrough::RustEngine` takes one if the line wrote a
# turn (`.turned!`): a look, a take and a move each take one. One that left
# the party in a different room from the one it started in is an `arrival`,
# and so is the one `Playthrough::Session.begin!` takes as a game opens, on the
# opening. A refusal or a redelivered line writes no turn and takes nothing.
# The Ruby turn loop, which only its own tests play, takes none. Taken under
# the game's lock, after the engine has written on its own connection and
# before the turn is answered; one Ruby transaction, so the copy is of one
# moment.
#
# EVERY ONE IS KEPT; nothing prunes them yet. The pull request that took one
# at every turn measured what a payload costs.
#
# WHAT ONE IS CALLED (`#label`) is what was typed for the turn, which is the
# scene's own `typed`, or "arrived in <room>" for an arrival. The pane groups
# them under the room each was taken in (`.by_room`).
#
# PUT BACK by `Playthrough::Checkpoint::Restore`, which leaves the turns played
# since as a dead branch and marks every later checkpoint `abandoned_at`.
#
# THE ENGINE NEVER READS THIS TABLE, so adding it needed no engine change.
#
# NO MODEL, NO NETWORK.
class Playthrough::Checkpoint < ApplicationRecord
  self.table_name = "playthrough_checkpoints"

  # What a payload's shape is; a restore refuses one it was not written for.
  VERSION = 1

  # The package's tables whose rows the engine updates in place: copied whole.
  WRITTEN_BACK = %w[playthrough_due_endings playthrough_npc_states playthrough_vitals].freeze

  # The package's tables the engine only appends to: marked by highest id.
  CUT_BACK = %w[
    playthrough_beats
    playthrough_blows
    playthrough_drifts
    playthrough_endings
    playthrough_floors
    playthrough_overreaches
    playthrough_passages
    playthrough_rests
    playthrough_tolls
    playthrough_visits
    playthrough_volitions
  ].freeze

  # The package's tables a restore never touches: the dead branch's.
  LEFT_STANDING = %w[
    playthrough_checkpoints
    playthrough_commands
    playthrough_feedbacks
    playthrough_paragraphs
  ].freeze

  # THIS GAME'S ROWS IN TWO TABLES THE PACKAGE READS ANOTHER WAY: its copies
  # of the world's things (`items`, updated in place and appended to) and the
  # history it wrote into the story (`world_events` carrying its id, appended).
  ITEMS = "items"
  WORLD_EVENTS = "world_events"

  # The element the Maker pane lists them in (`playthroughs/_maker_checkpoints`),
  # replaced where it stands at the end of every turn.
  LIST = "maker_checkpoint_list".freeze

  # How many of the newest the list shows before folding the rest under "Show
  # earlier": what fits the list's third of a phone's pane without scrolling.
  RECENT = 6

  # The columns of the playthrough row a turn moves.
  PERCEPTION_COLUMNS = %w[perception_profile perception_state].freeze
  PLAYTHROUGH_COLUMNS = (%w[current_location_id current_scene_id ended_at] + PERCEPTION_COLUMNS).freeze

  belongs_to :playthrough
  belongs_to :location
  belongs_to :scene, optional: true

  validates :payload, presence: true

  # THE CHECKPOINTS STILL ON THE GAME'S OWN LINE: every one a restore has not
  # taken the game back past (`abandoned_at`, written by
  # `Playthrough::Checkpoint::Restore`). Only these are offered.
  scope :live, -> { where(abandoned_at: nil) }

  # THE COLUMNS A LIST NEEDS: every one but the payload, which is the whole of
  # a game's rows and is read only by a restore.
  LISTED = %w[id playthrough_id location_id scene_id story_timestamp arrival abandoned_at created_at updated_at].freeze

  def abandoned? = abandoned_at.present?

  # WHAT THE OWNER SEES THIS CHECKPOINT AS: the line typed for the turn it was
  # taken after, as the turn's scene keeps it (`Scene#typed`), or "arrived in
  # <room>" for an arrival, the opening included.
  def label
    return "arrived in #{location.name}" if arrival?

    scene&.typed.presence || "a turn in #{location.name}"
  end

  # What a button that goes back here says it does, in its title.
  def going_back = arrival? ? "Go back to arriving in #{location.name}" : "Go back to just after “#{label}”"

  # PUTS THE GAME BACK HERE; see `Playthrough::Checkpoint::Restore`.
  def restore! = Restore.restore!(playthrough, self)

  # "FROM HERE" AND "FROM THE DOOR", as of `moment` (`Playthrough::MakerLine`
  # asks as of when its line was said), each the game's live checkpoint or nil:
  #
  #   here   the turn just before `moment`: the newest live checkpoint taken by
  #          then, whatever kind.
  #   door   the turn just before the party walked into the room it stood in
  #          then: the live checkpoint before that room's arrival, which is
  #          the last turn played in the room it came from. Walking back in
  #          from there tells the room afresh, so a change the Maker made to
  #          its words shows. Nil in the opening room, which nobody walked
  #          into. (Firstmate's ruling on the owner's direction, 2026-12-13:
  #          it keeps what "From the door" was for when only arrivals were
  #          kept, when it went back to the arrival before this room's.)
  #
  # The live checkpoints, by id, are the game's own line: a restore abandons
  # every one after the one it went back to, and play goes on from there.
  def self.here_and_door(playthrough, moment)
    live = playthrough.checkpoints.live.where(created_at: ..moment).order(id: :desc)
    here = live.first
    arrival = here && live.where(arrival: true).where(id: ..here.id).first
    [ here, arrival && live.where(id: ...arrival.id).first ]
  end

  # THE CHECKPOINTS IN A LIST, newest first, cut into runs taken in one room:
  # `[[location, [checkpoint, ...]], ...]`. A room walked out of and back into
  # is two runs, each led (at its foot) by its own arrival.
  def self.by_room(checkpoints)
    checkpoints.chunk_while { |newer, older| newer.location_id == older.location_id }
               .map { |run| [ run.first.location, run ] }
  end

  # The package's tables that none of the three lists above sorts, and the
  # names the three lists hold that the package does not: both empty, always.
  def self.unsorted
    sorted = WRITTEN_BACK + CUT_BACK + LEFT_STANDING
    package = Playthrough::SqlitePackage::PLAYTHROUGH_TABLES
    { unsorted: package - sorted, unknown: sorted - package, twice: sorted.tally.select { |_, n| n > 1 }.keys }
  end

  # THE GAME AS IT STANDS NOW, kept: one new checkpoint, at the room and scene
  # the game stands in, and whether the turn just played walked into that room
  # (`arrival`), which only the caller knows. Raises when the game stands
  # nowhere, which no started game does.
  def self.take!(playthrough, arrival:)
    connection = self.connection
    transaction do
      game = connection.select_one(Playthrough.where(id: playthrough.id).select(*PLAYTHROUGH_COLUMNS))
      raise ActiveRecord::RecordNotFound, "playthrough #{playthrough.id} no longer exists" if game.nil?

      # Keep legacy checkpoint bytes unchanged, and continue accepting old
      # payloads. Opted-in games keep both raw columns, not reinitialized state.
      game.except!(*PERCEPTION_COLUMNS) if PERCEPTION_COLUMNS.all? { |column| game[column].nil? }
      scene = Scene.find_by(id: game["current_scene_id"])
      create!(playthrough_id: playthrough.id, location_id: game["current_location_id"], scene: scene,
              story_timestamp: scene&.story_timestamp, arrival: arrival,
              payload: Reading.new(connection, playthrough).payload(game))
    end
  end

  # WHERE THE GAME STOOD, as `payload["playthrough"]` keeps it.
  def stood = payload.fetch("playthrough")

  # The rows of `table` this checkpoint copied whole, as stored.
  def rows(table) = payload.fetch("rows").fetch(table)

  # The highest id `table` held when this checkpoint was taken.
  def mark(table) = payload.fetch("marks").fetch(table)

  # THE READ BEHIND ONE CHECKPOINT: plain SQL against the primary, every value
  # as SQLite stores it, so writing it back later is byte for byte.
  class Reading
    attr_reader :connection, :playthrough

    def initialize(connection, playthrough)
      @connection = connection
      @playthrough = playthrough
    end

    def payload(game)
      {
        "version" => VERSION,
        "playthrough" => game,
        "rows" => (WRITTEN_BACK + [ ITEMS ]).to_h { |table| [ table, rows_of(table) ] },
        "marks" => (CUT_BACK + [ ITEMS, WORLD_EVENTS ]).to_h { |table| [ table, mark_of(table) ] },
        "progress" => progress
      }
    end

    private

    def id = Integer(playthrough.id)

    def rows_of(table)
      connection.select_all("SELECT * FROM #{connection.quote_table_name(table)} " \
                            "WHERE playthrough_id = #{id} ORDER BY id").to_a
    end

    def mark_of(table)
      connection.select_value("SELECT COALESCE(MAX(id), 0) FROM #{connection.quote_table_name(table)}").to_i
    end

    # Ids are keys of a JSON object, so they are strings here.
    def progress
      story = playthrough.story_id
      {
        "locations" => pairs(Location.where(story_id: story).select(:id, :last_protagonist_visit)),
        "world_mechanics" => pairs(WorldMechanic.where(story_id: story).select(:id, :last_run_at)),
        "world_events" => pairs(WorldEvent.where(story_id: story).where.not(scheduled_for: nil).select(:id, :fired_at))
      }
    end

    def pairs(relation)
      connection.select_rows(relation.reorder(:id)).to_h { |row_id, value| [ row_id.to_s, value ] }
    end
  end
end
