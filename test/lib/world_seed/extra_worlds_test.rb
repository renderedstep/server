require "test_helper"

# A second worlds directory, named by `EXTRA_WORLDS_DIR`, loaded beside the
# checked-in one by `WorldSeed::Loader.load_all` and by nothing else. The
# checked-in worlds are `SeededWorldsTest`'s to read, so they are left out of
# these loads; the world here is a sweep world copied into a scratch directory.
class WorldSeed::ExtraWorldsTest < ActiveSupport::TestCase
  WORLD = Rails.root.join("lib/engine_sweep/worlds/the-unfinished-workshop.yml")

  setup do
    @dir = Pathname.new(Dir.mktmpdir("worlds"))
    @had = ENV.key?(WorldSeed::EXTRA_VARIABLE)
    @previous = ENV[WorldSeed::EXTRA_VARIABLE]
  end

  teardown do
    @had ? ENV[WorldSeed::EXTRA_VARIABLE] = @previous : ENV.delete(WorldSeed::EXTRA_VARIABLE)
    FileUtils.remove_entry(@dir)
  end

  test "unset, there is no second directory and the load is the checked-in one alone" do
    ENV.delete(WorldSeed::EXTRA_VARIABLE)

    assert_nil WorldSeed.extra_directory
    assert_empty WorldSeed.extra_files
    loaded = WorldSeed.stub(:files, []) { WorldSeed::Loader.load_all(io: nil) }
    assert_empty loaded
  end

  test "set, its world files are loaded beside the checked-in ones, in order, and nothing else in it is" do
    FileUtils.cp(WORLD, @dir.join("b-workshop.yml"))
    @dir.join("notes.md").write("not a world")
    ENV[WorldSeed::EXTRA_VARIABLE] = @dir.to_s

    assert_equal [ @dir.join("b-workshop.yml").to_s ], WorldSeed.extra_files
    out = StringIO.new
    stories = BaseAgent.stub(:new, ->(*) { flunk "loading a world file asked a model something" }) do
      WorldSeed.stub(:files, []) { WorldSeed::Loader.load_all(io: out) }
    end

    assert_equal [ "The Unfinished Workshop" ], stories.map(&:title)
    assert_includes out.string, "Seeded world \"The Unfinished Workshop\""
  end

  test "the second directory is never one of the checked-in worlds" do
    FileUtils.cp(WORLD, @dir.join("workshop.yml"))
    ENV[WorldSeed::EXTRA_VARIABLE] = @dir.to_s

    assert_empty WorldSeed.files & WorldSeed.extra_files
  end

  test "a name for a directory that is not there loads nothing extra" do
    ENV[WorldSeed::EXTRA_VARIABLE] = @dir.join("missing").to_s

    assert_empty WorldSeed.extra_files
  end
end
