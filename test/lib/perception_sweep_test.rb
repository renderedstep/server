require "test_helper"

# Server-schema integration, like RectilinearSweepTest: the engine-owned
# vendored scripts/goldens stay byte-identical to the merge commit.
class PerceptionSweepTest < ActiveSupport::TestCase
  # Nested source/package databases must not be pinned to the suite's outer
  # transaction. Every write below stays inside a disposable scratch copy.
  self.use_transactional_tests = false

  def on_scratch
    Dir.mktmpdir("viewpoint-host") do |directory|
      file = File.join(directory, "game.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      EngineSweep::Parity::InProcess.new(:rust).on_file(file) do
        story = WorldSeed::Loader.load_file(Rails.root.join("test/fixtures/files/perception/world.yml"))
        yield story, directory
      end
    end
  end

  def play(game, line, token, **options)
    Playthrough::RustEngine.replaying([], **options) do
      Playthrough::Session.new(game.reload).play(line, request_token: token)
    end
  end

  test "both production start modes freeze the profile and retries apply movement once" do
    on_scratch do |story, _|
      narrated = Playthrough::Session.begin!(story).playthrough
      assert_equal "narrated", narrated.mode
      assert_equal "walls_v1", narrated.perception_profile
      assert narrated.items.find_by!(name: "red coin").noticed_at
      game = Playthrough::Session.begin!(story, mode: "player_narrates").playthrough
      initial = game.perception_state.deep_dup
      checkpoint = game.checkpoints.sole
      assert_raises(Playthrough::RustEngine::Stopped) do
        play(game, "/turn left", "turn-once", stop_after: "perception_move")
      end
      assert_equal "south", game.reload.perception_state.dig("player", "heading")
      assert game.commands.find_by!(request_token: "turn-once").blocks_later?
      2.times { play(game, "/turn left", "turn-once") }
      assert_equal "south", game.reload.perception_state.dig("player", "heading")
      assert game.commands.find_by!(request_token: "turn-once").journal.fetch("steps").key?("perception_move")
      checkpoint.restore!
      assert_equal initial, game.reload.perception_state
      play(game, "/step ahead", "after-restore")
      assert_equal 6, game.reload.perception_state.dig("player", "x")
      assert_equal "west", game.perception_state.dig("player", "heading")
    end
  end

  test "a packaged game copies state and journals verbatim and evolves independently" do
    on_scratch do |story, directory|
      game = Playthrough::Session.begin!(story, mode: "player_narrates").playthrough
      play(game, "/turn left", "before-copy")
      state = game.reload.perception_state.deep_dup
      raw = Playthrough.connection.select_value("SELECT perception_state FROM playthroughs WHERE id = #{game.id}")
      journal = game.commands.find_by!(request_token: "before-copy").journal.deep_dup
      archive = Playthrough::SqlitePackage.new(game).write!(File.join(directory, "copy.sqlite3.gz"))
      copy = Playthrough::SqlitePackage.expand!(archive)
      EngineSweep::Parity.on_database(copy) do
        forked = Playthrough.find(game.id)
        assert_equal "walls_v1", forked.perception_profile
        assert_equal raw, Playthrough.connection.select_value("SELECT perception_state FROM playthroughs WHERE id = #{game.id}")
        assert_equal journal, forked.commands.find_by!(request_token: "before-copy").journal
        play(forked, "/turn left", "copy-only")
        assert_equal "east", forked.reload.perception_state.dig("player", "heading")
      end
      assert_equal state, game.reload.perception_state
      assert_equal journal, game.commands.find_by!(request_token: "before-copy").journal
    end
  end

  test "a stored walk plays on the real Rust turn loop without any model" do
    script = EngineSweep::Script.load(Rails.root.join("test/fixtures/files/perception/walk.yml"))
    script.stub(:seed_file, Rails.root.join("test/fixtures/files/perception/world.yml")) do
      result = EngineSweep.run([ script ]).sole
      assert result.passed?, result.report
    end
  end
end
