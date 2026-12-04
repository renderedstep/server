require "test_helper"

class Artwork::PlanTest < ActiveSupport::TestCase
  include TemporaryArtRoot

  setup do
    @story = WorldSeed::Loader.load_file(Rails.root.join("db/seeds/worlds/the-lunar-cartographer.yml"))
    @grenn = @story.characters.find_by!(fullname: "Grenn Ollivar")
    @isbet = @story.protagonist
    @room = @story.opening_scene.location
    @plan = Artwork::Plan.new(Renpy::Export.opening(@story))
  end

  test "the opening's pictures are Grenn, Isbet, the room and Grenn's second expression, at the approved sizes" do
    shape = @plan.pictures.map { |picture| [ picture.key, picture.kind, picture.expression, picture.endpoint, picture.width, picture.height, picture.cutout ] }

    assert_equal [
      [ "c#{@grenn.id}", "standing", "neutral", FalImageAgent::TEXT_TO_IMAGE, 1024, 1536, true ],
      [ "c#{@isbet.id}", "side", "neutral", FalImageAgent::TEXT_TO_IMAGE, 1024, 1024, true ],
      [ "l#{@room.id}", "background", "neutral", FalImageAgent::TEXT_TO_IMAGE, 1920, 1080, false ],
      [ "c#{@grenn.id}-stern", "standing", "stern", FalImageAgent::EDIT, 1024, 1536, true ]
    ], shape
  end

  test "the bill is the plan's: $0.126 for the scene, $0.174 with the second expression, $0.048 for the trial" do
    assert_equal BigDecimal("0.174"), Artwork::Plan.bill(@plan.pictures)
    assert_equal BigDecimal("0.126"), Artwork::Plan.bill(@plan.pictures.reject(&:source_key))
    assert_equal BigDecimal("0.048"), Artwork::Plan.bill(@plan.select(only: [ "c#{@grenn.id}" ]))
  end

  test "a kept picture is not made again unless asked" do
    create(:artwork, subject: @room, file: "room.png")
    keep_picture("room.png")

    assert_not_includes @plan.select.map(&:key), "l#{@room.id}"
    assert_includes @plan.select(again: true).map(&:key), "l#{@room.id}"
  end

  test "an unknown key is refused before anything is sent" do
    error = assert_raises(Artwork::Plan::Refused) { @plan.select(only: [ "c999999" ]) }
    assert_match(/No picture c999999/, error.message)
  end

  test "a second expression needs its portrait kept or made in the same run" do
    stern = "c#{@grenn.id}-stern"
    error = assert_raises(Artwork::Plan::Refused) { @plan.select(only: [ stern ]) }
    assert_match(/add c#{@grenn.id} to ONLY/, error.message)

    assert_equal [ "c#{@grenn.id}", stern ], @plan.select(only: [ stern, "c#{@grenn.id}" ]).map(&:key)

    create(:artwork, :standing, subject: @grenn)
    keep_picture("character/req-standing.png")
    assert_equal [ stern ], @plan.select(only: [ stern ]).map(&:key)
  end

  test "a place with no description is not painted" do
    @room.update_column(:description, "")

    plan = Artwork::Plan.new(Renpy::Export.opening(@story.reload))
    assert_equal [ @room ], plan.unpaintable
    assert_not_includes plan.pictures.map(&:key), "l#{@room.id}"
  end
end
