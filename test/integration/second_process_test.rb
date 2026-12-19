require "test_helper"
require "open3"

# A SECOND PROCESS ON THE SAME DATABASE MUST NOT TAKE THE SERVER'S WRITE-AHEAD
# LOG AWAY. The playtest that found it: the owner presses "Not yet" (or keeps,
# or edits a paragraph), so the web process asks the engine to write; then
# `maker:answer`, `bin/rails runner` or a plain `sqlite3` opens the database
# and exits. With two copies of SQLite in the web process the engine's close
# had dropped the process's lock on the log's index, so that second process
# took itself for the last user, checkpointed, and deleted `-wal` and `-shm`
# while the server still held them: the next turn was lost, and once the file
# failed its integrity check. lib/one_sqlite.rb says why and how it is kept
# from happening.
#
# This is that sequence in one test process standing in for the server: its
# Active Record connection stays open throughout, as Puma's does.
class SecondProcessTest < ActionDispatch::IntegrationTest
  include PlaysOnRust

  WORLD = Rails.root.join("lib/engine_sweep/worlds/the-iron-gate-descends.yml")
  TO_THE_LAST_BEAT = [ "take the signet ring", "go to the obsidian maw", "go to Blackfang Tunnel",
                       "go to Blackfang Warren room 1", "go to Blackfang Warren room 2", "go to the dry cell" ].freeze

  setup do
    story = WorldSeed::Loader.new(YAML.safe_load_file(WORLD)).load!
    @game = Playthrough::Session.begin!(story).playthrough
    TO_THE_LAST_BEAT.each { |line| Playthrough::RustEngine.play(@game, line) }
    @database = Playthrough::RustEngine.database
  end

  test "the engine writing from the web process, then another process opening the database, leaves the log in place" do
    assert_equal "wal", ActiveRecord::Base.connection.select_value("PRAGMA journal_mode")

    # "Not yet": the web process asks the engine to write.
    post put_off_ending_playthrough_turns_path(@game)
    assert_redirected_to playthrough_path(@game, anchor: "bottom")
    assert_not_nil @game.due_ending.reload.declined_at

    # Another process opens the database, reads, and exits.
    assert_equal Playthrough.count, in_another_process("SELECT COUNT(*) FROM playthroughs")

    assert_path_exists "#{@database}-wal", "another process deleted the write-ahead log the server holds open"
    assert_path_exists "#{@database}-shm", "another process deleted the log's index the server holds open"

    # The next write works: the engine ends the story, and both the server's
    # own connection and a new process see the ending.
    Playthrough::RustEngine.play(@game, "/end")

    assert_predicate @game.reload, :over?
    assert_equal 1, in_another_process("SELECT COUNT(*) FROM playthrough_endings WHERE playthrough_id = #{@game.id}")
    assert_equal "ok", ActiveRecord::Base.connection.select_value("PRAGMA integrity_check")
    assert_equal "ok", in_another_process("PRAGMA integrity_check")
  end

  private

  # What a separate process reads: opens the database, asks one question,
  # closes it, exits.
  def in_another_process(sql)
    script = "require 'sqlite3'; db = SQLite3::Database.new(ARGV[0]); print db.get_first_value(ARGV[1]); db.close"
    out, err, status = Open3.capture3(RbConfig.ruby, "-rbundler/setup", "-e", script, @database, sql)
    assert_predicate status, :success?, err

    out.match?(/\A\d+\z/) ? Integer(out) : out
  end
end
