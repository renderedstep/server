require "test_helper"

class WorldSeed::PerceptionTest < ActiveSupport::TestCase
  def document
    WorldSeed.parse(Rails.root.join("test/fixtures/files/perception/world.yml").read)
  end

  test "export and generation snapshot forks rebind the opening room by natural key" do
    story = WorldSeed::Loader.new(document).load!
    exported = WorldSeed::Exporter.new(story).document
    assert_equal document.dig("story", "starting_stance"), exported.dig("story", "starting_stance")
    Story::Snapshot.capture!(story)
    forked = Story::Fork.new(story).create!
    assert_equal "walls_v1", forked.perception_profile
    assert_equal forked.opening_location.id, forked.starting_stance.fetch("room")
    assert_not_equal story.opening_location.id, forked.starting_stance.fetch("room")
    assert_equal story.starting_stance.except("room"), forked.starting_stance.except("room")
    WorldSeed::Loader.new(exported).load!
    assert_equal story.starting_stance, story.reload.starting_stance
  end

  test "re-seeding without opt-in clears only future game settings" do
    story = WorldSeed::Loader.new(document).load!
    game = create(:playthrough, story: story, current_location: story.opening_location)
    before = game.attributes
    legacy = document
    legacy.fetch("story").except!("perception_profile", "starting_stance")
    WorldSeed::Loader.new(legacy).load!
    assert_nil story.reload.perception_profile
    assert_nil story.starting_stance
    assert_equal before, game.reload.attributes
    exported = WorldSeed::Exporter.new(story).document.fetch("story")
    assert_not exported.key?("perception_profile")
    assert_not exported.key?("starting_stance")
  end

  test "bad versions headings and cells fail atomically instead of guessing a stance" do
    [ { "perception_profile" => "walls_v2" },
      { "starting_stance" => { "room" => "The Crooked Hall", "x" => 5, "y" => 5, "heading" => "west" } },
      { "starting_stance" => { "room" => "The Crooked Hall", "x" => 7, "y" => 1, "heading" => "up" } },
      { "starting_stance" => { "room" => "The Back Room", "x" => 5, "y" => 5, "heading" => "west" } } ].each do |change|
      invalid = document
      invalid.fetch("story").merge!(change)
      assert_no_difference "Story.count" do
        assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(invalid).load! }
      end
    end
  end
end
