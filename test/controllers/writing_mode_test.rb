require "test_helper"

# THE BROWSER'S HALF OF WRITING MODE: keep, edit and rewrite under every
# paragraph a model drafted, in a game no invited player plays; the owner's
# version in the draft's place with the draft folded beneath it; the check's
# note under words that disagree with the records; and the verdict buttons
# left as they are. Every decision is the engine's and the session's
# (`WritingModeSweepTest`); these hold the requests and the page.
class WritingModeControllerTest < ActionDispatch::IntegrationTest
  include PlaysOnRust

  setup do
    @story = WorldSeed::Loader.load_file(Rails.root.join("lib/engine_sweep/worlds/a-bell-nobody-has-rung.yml"))
  end

  test "every paragraph a model drafted has keep, edit and rewrite, and nothing is folded before it is acted on" do
    game = Playthrough::Session.begin!(@story).playthrough
    opening = game.current_scene

    get playthrough_path(game)

    controls = "footer.revise##{dom_id(opening, :paragraph)}"
    action = playthrough_paragraph_revision_path(game, opening)
    assert_select "#{controls} form[action=?] input[name=revision][value=kept]", action
    assert_select "#{controls} form[action=?] input[type=submit][value=keep]", action
    assert_select "#{controls} details.edit form[action=?] textarea[name=text]", action, text: opening.description
    assert_select "#{controls} details.edit input[name=revision][value=edited]"
    assert_select "#{controls} details.rewrite textarea[name=text]", text: ""
    assert_select "#{controls} details.rewrite input[name=revision][value=rewritten]"
    assert_select ".entry .turn", opening.description
    assert_select "details.draft", count: 0
  end

  test "an edit takes the draft's place in the log, the draft folded beneath it" do
    game = Playthrough::Session.begin!(@story).playthrough
    opening = game.current_scene

    post playthrough_paragraph_revision_path(game, opening), params: { revision: "edited", text: "You stand in the cold hall with Oda." }
    assert_redirected_to playthrough_path(game, anchor: dom_id(opening, :paragraph))

    paragraph = game.paragraphs.sole
    get playthrough_path(game)
    assert_select "##{dom_id(paragraph)}.turn", "You stand in the cold hall with Oda."
    assert_select ".entry p.revision", "edited"
    assert_select ".entry details.draft summary", "the model's draft"
    assert_select ".entry details.draft .draft-text", opening.description
    assert_select ".entry .notice", count: 0, message: "a clean check is not shown under every line"
    assert_select "footer.revise details.edit textarea[name=text]", text: "You stand in the cold hall with Oda."
  end

  test "a kept draft is the draft's words, with nothing to fold" do
    game = Playthrough::Session.begin!(@story).playthrough
    opening = game.current_scene

    post playthrough_paragraph_revision_path(game, opening), params: { revision: "kept" }

    assert_equal opening.description, game.paragraphs.sole.text
    get playthrough_path(game)
    assert_select ".entry p.revision", "kept"
    assert_select ".entry .turn", opening.description
    assert_select "details.draft", count: 0
    assert_select "footer.revise input[type=submit].chosen[value=keep]"
  end

  test "a rewrite the records disagree with is kept, and the check's note is under it" do
    game = Playthrough::Session.begin!(@story).playthrough
    opening = game.current_scene

    post playthrough_paragraph_revision_path(game, opening), params: { revision: "rewritten", text: "Ilse stands there and" }

    get playthrough_path(game)
    assert_select ".entry .turn", "Ilse stands there and"
    assert_select ".entry p.revision", "rewritten"
    assert_select ".entry .notice", /Checked against what the game records for this turn/
    assert_select ".entry .notice", /stops mid-sentence/
  end

  test "an empty rewrite is not kept, and the page says why" do
    game = Playthrough::Session.begin!(@story).playthrough
    opening = game.current_scene

    post playthrough_paragraph_revision_path(game, opening), params: { revision: "rewritten", text: "  " }

    assert_redirected_to playthrough_path(game, anchor: dom_id(opening, :paragraph))
    assert_match(/Those words were not kept/, flash[:alert])
    assert_empty game.paragraphs
  end

  test "an invited player's game and a game the player narrates have no controls, and a POST is refused" do
    invited = Playthrough::Session.begin!(@story, player: create(:player)).playthrough
    get playthrough_path(invited)
    assert_select "footer.revise", count: 0

    post playthrough_paragraph_revision_path(invited, invited.current_scene), params: { revision: "kept" }
    assert_match(/Those words were not kept/, flash[:alert])
    assert_empty invited.paragraphs

    narrating = Playthrough::Session.begin!(@story, mode: "player_narrates").playthrough
    get playthrough_path(narrating)
    assert_select "footer.revise", count: 0
  end

  # THE VERDICT BUTTONS STAY AS THEY ARE: they judge the model's draft, which
  # the scene still holds, and a revision neither moves nor clears them.
  test "the verdict buttons under a revised paragraph still judge the turn" do
    game = Playthrough::Session.begin!(@story).playthrough
    opening = game.current_scene
    Playthrough::Feedback.record(playthrough: game, scene: opening, verdict: "weak")

    post playthrough_paragraph_revision_path(game, opening), params: { revision: "rewritten", text: "You wait in the hall." }

    assert_equal "weak", game.feedbacks.find_by!(scene: opening).verdict
    get playthrough_path(game)
    assert_select "##{dom_id(opening, :verdict)} form.marks[aria-label=?]", "your verdict on this turn"
  end

  private

  def dom_id(...) = ActionView::RecordIdentifier.dom_id(...)
end
