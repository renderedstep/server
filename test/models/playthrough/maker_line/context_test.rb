require "test_helper"

# What a message from the Maker pane carries of the screen it was sent from:
# pocket-kit's device block, each value kept only if pocket-kit's own pattern
# passes it, and the replay saved by pocket-kit and named rather than carried.
class Playthrough::MakerLine::ContextTest < ActiveSupport::TestCase
  Context = Playthrough::MakerLine::Context

  # The smallest list of rrweb events pocket-kit will keep: a Meta event and a
  # full snapshot.
  REPLAY = [ { "type" => 4, "timestamp" => 1, "data" => { "href" => "http://localhost/" } },
             { "type" => 2, "timestamp" => 2, "data" => { "node" => {} } } ].to_json.freeze

  setup do
    @replays = Pathname.new(Dir.mktmpdir("replays"))
    @directory = PocketKit.replay.directory
    PocketKit.replay.directory = @replays.to_s
  end

  teardown do
    PocketKit.replay.directory = @directory
    FileUtils.remove_entry(@replays)
  end

  def params(hash) = ActionController::Parameters.new(hash)

  test "the device block is pocket-kit's, and a value its pattern refuses is dropped" do
    context = Context.from(params(device: { screen: "375x667", viewport: "375x524", visual_viewport: "375x346",
                                            standalone: "true", color_scheme: "dark", pixel_ratio: "3",
                                            user_agent: "Mozilla/5.0 (iPhone)" }))

    assert_equal({ "user_agent" => "Mozilla/5.0 (iPhone)", "screen" => "375x667", "viewport" => "375x524",
                   "visual_viewport" => "375x346", "pixel_ratio" => "3", "standalone" => "true",
                   "color_scheme" => "dark" }, context)

    assert_equal({ "screen" => "375x667" }, Context.from(params(device: { screen: "375x667", viewport: "huge",
                                                                          color_scheme: "<b>" })))
  end

  test "a replay is saved by pocket-kit and named by its id, its file, its size and its viewer" do
    context = Context.from(params(device: { screen: "375x667" }, replay: REPLAY), viewer: ->(id) { "/replays/#{id}" })

    replay = context.fetch("replay")
    assert_match PocketKit::Replay::ID_FORMAT, replay["id"]
    assert_equal @replays.join("#{replay['id']}.json").to_s, replay["path"]
    assert_equal JSON.parse(REPLAY), JSON.parse(File.read(replay["path"]))
    assert_equal 2, replay["events"]
    assert_equal "/replays/#{replay['id']}", replay["viewer"]
  end

  test "a replay pocket-kit will not keep is left out, and the message still goes" do
    context = Context.from(params(device: { screen: "375x667" }, replay: "[1, 2"))

    assert_equal({ "screen" => "375x667" }, context)
    assert_empty @replays.children
  end

  test "with replay off nothing is saved, whatever the page sent" do
    enabled = PocketKit.replay.enabled
    PocketKit.replay.enabled = false

    assert_nil Context.from(params(replay: REPLAY))
    assert_empty @replays.children
  ensure
    PocketKit.replay.enabled = enabled
  end

  test "a page that sent nothing has no context at all" do
    assert_nil Context.from(params({}))
    assert_nil Context.from(params(device: "375x667"))
  end
end
