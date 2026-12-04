require "test_helper"

class ArtworkTest < ActiveSupport::TestCase
  include TemporaryArtRoot

  test "the factory's picture is valid" do
    assert_predicate build(:artwork), :valid?
    assert_predicate build(:artwork, :standing), :valid?
    assert_predicate build(:artwork, :side), :valid?
  end

  test "a background is of a place, a portrait of a person, and only a standing person has expressions" do
    assert_not_predicate build(:artwork, subject: create(:character)), :valid?
    assert_not_predicate build(:artwork, :standing, subject: create(:location)), :valid?
    assert_not_predicate build(:artwork, :side, expression: "stern"), :valid?
    assert_not_predicate build(:artwork, :standing, expression: "furious"), :valid?
    assert_predicate build(:artwork, :standing, expression: "stern"), :valid?
  end

  test "the picture shown is the newest take whose file is on this machine, its cut-out first" do
    room = create(:location)
    older = create(:artwork, subject: room, file: "older.png")
    keep_picture("older.png")
    create(:artwork, subject: room, file: "lost.png")
    create(:artwork, subject: room, file: nil)

    assert_equal older, Artwork.current(room, "background")

    person = create(:character)
    portrait = create(:artwork, :standing, subject: person)
    assert_nil Artwork.current(person, "standing")
    keep_picture(portrait.file)
    assert_equal portrait.path, Artwork.current(person, "standing").shown_path
    keep_picture(portrait.cutout_file)
    assert_equal portrait.cutout_path, portrait.shown_path
  end

  test "pictures go with the place or the person they are of" do
    person = create(:character)
    portrait = create(:artwork, :standing, subject: person)
    create(:artwork, :standing, subject: person, expression: "stern", source: portrait)

    assert_difference -> { Artwork.count }, -2 do
      person.destroy!
    end
  end
end
