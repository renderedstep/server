require "test_helper"

# A server-schema integration walk, not a new engine-owned canonical golden.
# The pinned engine predates this server migration: keep its vendored script
# set byte-identical, and run this additional stored script against the same
# real Rust turn loop, expectations and invariants on a scratch database.
class RectilinearSweepTest < ActiveSupport::TestCase
  test "the migrated schema retains occupied floors while walking doors and stairs" do
    script = EngineSweep::Script.load(Rails.root.join("test/fixtures/files/rectilinear/walk.yml"))
    script.stub(:seed_file, Rails.root.join("test/fixtures/files/rectilinear/world.yml")) do
      result = EngineSweep.run([ script ]).sole
      assert result.passed?, result.report
    end
  end
end
