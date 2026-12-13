require "test_helper"
require_relative "../support/per_step_engine"

# A `restore:` STEP, walked on the Rust engine the way the sweep walks: the
# script beside this test (`a-checkpoint-at-every-door.yml`) puts a game back
# at its first arrival after a fight with a flood, a ledger taken and a friend
# following, and then plays on. Held here until the engine repository carries
# the script and its golden (see the script's header); until then this is
# what holds it to its expectations, the invariants, and what the doctor and
# the audit say -- that a dead branch is not a defect -- in the checks file
# beside it.
class EngineSweepRestoreTest < ActiveSupport::TestCase
  DIRECTORY = Rails.root.join("test/fixtures/files/engine_sweep_scripts")
  SCRIPT = DIRECTORY.join("a-checkpoint-at-every-door.yml")
  CHECKS = DIRECTORY.join("a-checkpoint-at-every-door.checks.json")

  setup do
    skip "the Rust engine's extension is not built" if Playthrough::RustEngine.extension.nil?
  end

  def script = EngineSweep::Script.load(SCRIPT)

  # A script written for one test, beside a scratch copy of the fixture's world.
  def written(steps)
    file = Rails.root.join("tmp", "restore-#{SecureRandom.hex(4)}.yml")
    file.write({ "story" => "The Counting House by the Ford", "steps" => steps }.to_yaml)
    EngineSweep::Script.load(file)
  ensure
    file&.delete if file&.exist?
  end

  test "a restore puts the game back at the arrival, and the walk plays on from there" do
    result = EngineSweep.run([ script ]).sole

    assert result.passed?, result.failures.map(&:to_s).join("\n")
  end

  test "the doctor and the audit read the dead branch as no defect, as the checks file says" do
    engine = EngineSweep::Parity::InProcess.new(:rust)
    checks = Dir.mktmpdir("restore-checks") do |directory|
      played = engine.play_in(directory, script)
      EngineSweep::Parity.on_database(played.file) { EngineSweep::RustGates.checks(script) }
    end

    frozen = JSON.parse(CHECKS.read)
    assert_equal frozen.except("script"), checks
    # Two narrated turns were left on the dead branch, and nothing is said of them.
    assert_match(/\A3 scenes, nothing to report/, checks.dig("audit", "headline"))
  end

  test "a command engine plays the same walk, the runner restoring and taking the checkpoints" do
    shared = EngineSweep::Parity::Command.new("per-step", shared_database: true, launch: PerStepEngine.method(:launch))
    in_process = EngineSweep::Parity::InProcess.new(:rust)

    assert_equal in_process.play(script), shared.play(script).map { |dump| dump.merge("shown" => nil) }
  end

  test "a checkpoint on the dead branch is never gone back to by pointer" do
    steps = [ { "id" => "in", "type" => "go to the Counting House" },
              { "id" => "on", "type" => "go to the Back Lane" },
              { "restore" => "in" },
              { "restore" => "on" } ]

    error = assert_raises(Playthrough::Checkpoint::Restore::Refused) do
      EngineSweep::Parity::InProcess.new(:rust).play(written(steps))
    end
    assert_equal :abandoned, error.reason
  end

  test "a restore to a turn in the middle of a room stands the game as that turn left it" do
    steps = [ { "type" => "go to the Counting House" },
              { "id" => "taken", "type" => "take the ledger" },
              { "type" => "go to the Yard" },
              { "restore" => "taken",
                "expect" => { "location" => "The Counting House (realized)", "carrying" => [ "ledger" ], "here" => [] } },
              { "type" => "go to the Yard", "expect" => { "location" => "The Yard (realized)", "carrying" => [ "ledger" ] } } ]
    walked = written(steps)

    result = EngineSweep.run([ walked ]).sole
    assert result.passed?, result.failures.map(&:to_s).join("\n")
  end

  test "a step that played no turn took no checkpoint, and restoring it fails the walk" do
    steps = [ { "id" => "nowhere", "type" => "go to the moon" }, { "restore" => "nowhere" } ]

    error = assert_raises(EngineSweep::InvalidScript) { EngineSweep::Parity::InProcess.new(:rust).play(written(steps)) }
    assert_match(/took no checkpoint/, error.message)
  end

  test "a restore names an earlier typed step of the same player, and is nothing else" do
    {
      [ { "restore" => "later" }, { "id" => "later", "type" => "look" } ] => /earlier typed step/,
      [ { "id" => "in", "type" => "look" }, { "restore" => "in", "player" => "second" } ] => /same player/,
      [ { "id" => "in", "type" => "look" }, { "restore" => "in", "type" => "look" } ] => /can only be one/,
      [ { "id" => "in", "type" => "look" }, { "restore" => "in", "npc_action" => "follow" } ] => /npc_action/
    }.each do |steps, message|
      error = assert_raises(EngineSweep::InvalidScript) { written(steps) }
      assert_match message, error.message
    end
  end

  test "the Ruby walk takes no checkpoints, so it refuses a restore" do
    steps = [ { "id" => "in", "type" => "go to the Counting House" }, { "restore" => "in" } ]

    error = assert_raises(EngineSweep::InvalidScript) { EngineSweep.run([ written(steps) ], engine: :ruby) }
    assert_match(/only the Rust walk/, error.message)
  end
end
