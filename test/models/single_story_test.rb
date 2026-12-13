require "test_helper"

# `SingleStory`, the setting a copy of the app is run for one story by. The
# pages it changes are `SingleStoryPagesTest`'s.
class SingleStoryTest < ActiveSupport::TestCase
  setup do
    @story = create(:story, title: "The Pit")
    @other = create(:story, title: "Elsewhere")
  end

  def with_single_story(title)
    prior = ENV["SINGLE_STORY"]
    ENV["SINGLE_STORY"] = title
    yield
  ensure
    prior.nil? ? ENV.delete("SINGLE_STORY") : ENV["SINGLE_STORY"] = prior
  end

  test "unset, it is off and every story is offered" do
    assert_not SingleStory.on?
    assert_nil SingleStory.story
    assert_equal [ @story, @other ].sort_by(&:id), SingleStory.stories.order(:id).to_a
    assert SingleStory.allows?(@other.id)
  end

  test "a blank value is unset" do
    with_single_story("  ") { assert_not SingleStory.on? }
  end

  test "set, it names one story and allows only that one" do
    with_single_story("The Pit") do
      assert SingleStory.on?
      assert_equal @story, SingleStory.story
      assert_equal [ @story ], SingleStory.stories.to_a
      assert SingleStory.allows?(@story.id.to_s)
      assert_not SingleStory.allows?(@other.id)
      assert_not SingleStory.allows?(nil)
    end
  end

  test "a title the database does not have names no story and allows none" do
    with_single_story("Nowhere") do
      assert SingleStory.on?
      assert_nil SingleStory.story
      assert_empty SingleStory.stories
      assert_not SingleStory.allows?(@story.id)
      assert_nil SingleStory.open_game
    end
  end

  test "the open game is the owner's latest one of the story that has not ended" do
    with_single_story("The Pit") do
      older = create(:playthrough, story: @story, created_at: 2.days.ago)
      latest = create(:playthrough, story: @story, created_at: 1.day.ago)
      create(:playthrough, story: @story, ended_at: Time.current)
      create(:playthrough, story: @story, player: Player.invite!("Ada").first)
      create(:playthrough, story: @other)

      assert_equal latest, SingleStory.open_game

      latest.update!(ended_at: Time.current)
      assert_equal older, SingleStory.open_game
    end
  end
end
