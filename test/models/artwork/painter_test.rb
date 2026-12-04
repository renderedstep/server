require "test_helper"

# The one thing that spends, against a fake fal server (test/support/fake_fal.rb):
# no network, no key, no cost.
class Artwork::PainterTest < ActiveSupport::TestCase
  include TemporaryArtRoot

  setup do
    @fal = FakeFal.new
    @story = WorldSeed::Loader.load_file(Rails.root.join("db/seeds/worlds/the-lunar-cartographer.yml"))
    @grenn = @story.characters.find_by!(fullname: "Grenn Ollivar")
    @plan = Artwork::Plan.new(Renpy::Export.opening(@story))
  end

  teardown { @fal.stop }

  def painter(cap) = Artwork::Painter.new(agent: FalImageAgent.new(key: "test-key", queue: @fal.url, poll: 0), cap: cap, io: nil)

  test "the trial makes Grenn's portrait and its cut-out and keeps both, with everything sent on the row" do
    trial = @plan.select(only: [ "c#{@grenn.id}" ])
    painter = painter("0.06")

    artwork = painter.paint!(trial).sole

    assert_equal BigDecimal("0.048"), painter.spent
    assert_equal [ "/#{FalImageAgent::TEXT_TO_IMAGE}", "/#{FalImageAgent::REMOVE_BACKGROUND}" ], @fal.submissions.map(&:path)
    sent = @fal.submissions.first.body
    assert_equal({ "prompt" => trial.sole.prompt, "image_size" => { "width" => 1024, "height" => 1536 }, "num_images" => 1 }, sent)
    assert_equal({ "image_url" => "#{@fal.url}/files/req-1.png" }, @fal.submissions.last.body)

    assert_equal [ @grenn, "standing", "neutral" ], [ artwork.subject, artwork.kind, artwork.expression ]
    assert_equal [ trial.sole.prompt, FakeFal::SEED, "req-1", "req-2" ], [ artwork.prompt, artwork.seed, artwork.request_id, artwork.cutout_request_id ]
    assert_equal BigDecimal("0.048"), artwork.total_price
    assert_equal "\x89PNG fake req-1.png".b, artwork.path.binread
    assert_equal "\x89PNG fake req-2-cut.png".b, artwork.cutout_path.binread
    assert_equal artwork.cutout_path, artwork.shown_path
    assert artwork.path.to_s.start_with?(Artwork.root.to_s)
  end

  test "a bill over the cap is refused before anything is sent" do
    error = assert_raises(Artwork::Painter::OverCap) { painter("0.10").paint!(@plan.pictures) }

    assert_match(/\$0\.174, over the cap of \$0\.100\. Nothing was sent/, error.message)
    assert_empty @fal.requests
    assert_equal 0, Artwork.count
  end

  test "the second expression is an edit of the kept portrait, sent inline" do
    portrait = painter("1").paint!(@plan.select(only: [ "c#{@grenn.id}" ])).sole

    stern = painter("1").paint!(@plan.select(only: [ "c#{@grenn.id}-stern" ])).sole

    edit = @fal.submissions.find { |request| request.path == "/#{FalImageAgent::EDIT}" }
    assert_equal [ "data:image/png;base64,#{Base64.strict_encode64(portrait.path.binread)}" ], edit.body["image_urls"]
    assert_equal Artwork::Prompt.expression("stern"), edit.body["prompt"]
    assert_equal [ portrait, "stern", FalImageAgent::EDIT ], [ stern.source, stern.expression, stern.endpoint ]
    assert stern.cutout_path.file?
  end

  test "a call fal fails stops the run, and what was paid stays on record" do
    @fal.fail_next("500 Internal Server Error", "boom")

    assert_raises(FalImageAgent::Error) { painter("1").paint!(@plan.select(only: [ "c#{@grenn.id}" ])) }
    assert_equal 0, Artwork.count, "a refused submission costs nothing and leaves no row"
  end
end
