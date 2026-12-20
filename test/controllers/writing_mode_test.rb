require "test_helper"
# turbo-rails mixes its broadcast helper into every test case only once Action
# Cable has loaded, and Action Cable loads lazily, on the first page that
# subscribes to a stream. So `capture_turbo_stream_broadcasts` existed here only
# when an earlier test in the same process had rendered one: the broadcast test
# run on its own, or first in its worker, had no such method. Loaded and
# included here, it does not depend on what ran before it.
require "turbo/broadcastable/test_helper"

# THE BROWSER'S HALF OF WRITING MODE: keep, edit and rewrite under every
# paragraph a model drafted, in a game no invited player plays; the owner's
# version in the draft's place with the draft folded beneath it; the check's
# note under words that disagree with the records; and the verdict buttons
# left as they are. Every decision is the engine's and the session's
# (`WritingModeSweepTest`); these hold the requests and the page.
class WritingModeControllerTest < ActionDispatch::IntegrationTest
  include PlaysOnRust
  include Turbo::Broadcastable::TestHelper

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
    # In the player's words, and never the engine's row ids ("no words were
    # given for scene 48 in playthrough 7").
    assert_equal "Those words were not kept: the box was empty.", flash[:alert]
    assert_empty game.paragraphs
  end

  # A SECOND DEVICE OPEN ON THE GAME IS SENT THE REVISED LOG, rather than
  # keeping the draft until its next turn.
  test "a revision redraws the story on every page open on the game" do
    game = Playthrough::Session.begin!(@story).playthrough
    opening = game.current_scene

    streams = capture_turbo_stream_broadcasts(game) do
      post playthrough_paragraph_revision_path(game, opening), params: { revision: "edited", text: "You stand in the cold hall." }
    end

    log = streams.find { |s| s["action"] == "replace" && s["target"] == "turn_log" }
    assert log, "the log was not redrawn: #{streams.map { |s| s['target'] }}"
    assert_includes log.at_css("template").inner_html, "You stand in the cold hall."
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

  # STAGE 2: WHAT THE PERSON SAID, as a line of its own under "talking to",
  # above the paragraph the narrator wrote around it.
  test "a conversation shows what the person said under talking to, above the paragraph, with its own controls" do
    game, talked, oda = talk_to_oda

    get playthrough_path(game)

    entry = ".entry:last-of-type .said"
    assert_select "#{entry} > .speaking + .line", SAID
    assert_select "#{entry} > .line + footer.revise##{dom_id(talked, :"line_#{oda.id}")} + .turn", NARRATED
    action = playthrough_line_revision_path(game, talked, oda)
    controls = "footer.revise##{dom_id(talked, :"line_#{oda.id}")}"
    assert_select "#{controls} form[action=?] input[name=revision][value=kept]", action
    assert_select "#{controls} details.edit form[action=?] textarea[name=text]", action, text: SAID
    assert_select "#{controls} details.rewrite textarea[name=text][aria-label=?]", "rewrite what Oda said", text: ""
    assert_select "footer.revise##{dom_id(talked, :paragraph)}", 1, "the paragraph keeps its own controls"
    assert_select "#{entry} details.draft", count: 0
  end

  test "an edited line takes the answer's place, the answer folded beneath it, and the paragraph is untouched" do
    game, talked, oda = talk_to_oda

    post playthrough_line_revision_path(game, talked, oda), params: { revision: "edited", text: "\"Ask the prior. Now go.\"" }
    assert_redirected_to playthrough_path(game, anchor: dom_id(talked, :"line_#{oda.id}"))

    line = game.paragraphs.lines.sole
    assert_equal [ "edited", oda.id ], [ line.revision, line.character_id ]
    get playthrough_path(game)
    assert_select "##{dom_id(line)}.line", "\"Ask the prior. Now go.\""
    assert_select "##{dom_id(line)} + p.revision", "edited"
    assert_select "##{dom_id(line)} + p.revision + details.draft summary", "what Oda said in the model's draft"
    assert_select "details.draft .draft-text", SAID
    assert_select ".entry:last-of-type .turn", NARRATED
    assert_select ".entry:last-of-type .notice", count: 0, message: "a clean check is not shown under a line"
  end

  test "a kept line is the answer's words, and a rewrite the records disagree with carries the check's note" do
    game, talked, oda = talk_to_oda

    post playthrough_line_revision_path(game, talked, oda), params: { revision: "kept" }
    get playthrough_path(game)
    assert_select ".entry:last-of-type .line", SAID
    assert_select ".entry:last-of-type p.revision", "kept"
    assert_select "details.draft", count: 0
    assert_select "footer.revise##{dom_id(talked, :"line_#{oda.id}")} input[type=submit].chosen[value=keep]"

    post playthrough_line_revision_path(game, talked, oda), params: { revision: "rewritten", text: "\"Ask the prior and" }
    get playthrough_path(game)
    assert_select ".entry:last-of-type .line", "\"Ask the prior and"
    assert_select ".entry:last-of-type p.revision", "rewritten"
    assert_select ".entry:last-of-type .line ~ .notice", /stops mid-sentence/
  end

  test "a line nobody said is refused in the engine's words" do
    game, talked, = talk_to_oda

    post playthrough_line_revision_path(game, talked, game.story.protagonist), params: { revision: "kept" }

    assert_match(/Those words were not kept/, flash[:alert])
    assert_empty game.paragraphs
  end

  test "an invited player's log shows no line and no controls" do
    invited = Playthrough::Session.begin!(@story, player: create(:player)).playthrough
    replying(*conversation) { Playthrough::Session.new(invited).play("/talk Oda") }

    get playthrough_path(invited)
    assert_select ".speaking", /talking to Oda/
    assert_select ".line", count: 0
    assert_select "footer.revise", count: 0
  end

  private

  SAID = "Oda leans on her broom. \"The bell? Ask the prior.\"".freeze
  NARRATED = "Oda leans on her broom and tells you to ask the prior about the bell.".freeze

  def talk_to_oda
    game = Playthrough::Session.begin!(@story).playthrough
    talked = EngineSweep.without_a_model { replying(*conversation) { Playthrough::Session.new(game).play("/talk Oda") } }
    [ game, talked, Playthrough::Paragraph.replies(talked).sole.character ]
  end

  # A conversation is two passes: the person answers as themselves, then the
  # narrator writes the paragraph around the answer.
  def conversation
    [ reply(:character, { "pre_thought" => "A visitor.", "pre_feeling" => "patient", "action" => SAID,
                          "post_thought" => "She will not let it lie.", "post_feeling" => "dry",
                          "inner_resolution" => "I will finish the floor.", "engine_action" => "none" }),
      reply(:"interaction-narration", NARRATED) ]
  end

  def dom_id(...) = ActionView::RecordIdentifier.dom_id(...)
end
