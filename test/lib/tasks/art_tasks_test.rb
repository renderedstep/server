require "test_helper"
require "rake"

# `rake art:prompts` is free and `rake art:generate` refuses before it spends.
# Neither test reads a key: reading one here would fail the test.
class ArtTasksTest < ActiveSupport::TestCase
  include TemporaryArtRoot

  TASKS = %w[art:prompts art:generate].freeze

  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("art:generate")
    TASKS.each { |name| Rake::Task[name].reenable }
    @story = WorldSeed::Loader.load_file(Rails.root.join("db/seeds/worlds/the-lunar-cartographer.yml"))
    @grenn = @story.characters.find_by!(fullname: "Grenn Ollivar")
  end

  teardown { %w[CAP ONLY AGAIN].each { |name| ENV.delete(name) } }

  def no_key!(&block)
    FalImageAgent.stub(:key_from_1password, -> { flunk "the fal key was read" }, &block)
  end

  test "art:prompts prints every prompt in full and the bill, and reads no key" do
    out, = no_key! { capture_io { Rake::Task["art:prompts"].invoke(@story.title) } }

    Rails.root.glob("test/fixtures/files/art/*.txt").each { |approved| assert_includes out, approved.read }
    assert_includes out, "== c#{@grenn.id}  Grenn Ollivar -- standing, 1024x1536"
    assert_includes out, "The bill: $0.174 for all 4 pictures; $0.174 for the 4 not kept yet."
  end

  test "art:generate will not start without a cap" do
    error = no_key! { assert_raises(SystemExit) { capture_io { Rake::Task["art:generate"].invoke(@story.title) } } }
    assert_not error.success?
  end

  test "art:generate refuses a bill over the cap before reading the key or sending anything" do
    ENV["CAP"] = "0.10"

    _, err = no_key! do
      capture_io { assert_raises(SystemExit) { Rake::Task["art:generate"].invoke(@story.title) } }
    end

    assert_match(/The bill is \$0\.174, over the cap of \$0\.100\. Nothing was sent\./, err)
    assert_equal 0, Artwork.count
  end

  test "art:generate prices only what ONLY names, so the trial fits a $0.06 cap" do
    ENV["CAP"] = "0.04"
    ENV["ONLY"] = "c#{@grenn.id}"

    _, err = no_key! do
      capture_io { assert_raises(SystemExit) { Rake::Task["art:generate"].invoke(@story.title) } }
    end

    assert_match(/The bill is \$0\.048, over the cap of \$0\.040/, err)
  end
end
