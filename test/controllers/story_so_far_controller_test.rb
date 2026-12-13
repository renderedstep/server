require "test_helper"

# THE BROWSER'S HALF OF THE STORY SO FAR: one page per game the owner plays,
# every line by place and then by person, the owner's lines and the drafts in
# full, the places that still hold only drafts, and keep / edit / rewrite
# under every line -- the log's own controls, posting to the log's own
# routes and coming back here. The reading is `Playthrough::StorySoFarTest`'s;
# these hold the page and the requests.
class StorySoFarControllerTest < ActionDispatch::IntegrationTest
  include PlaysOnRust

  SAID = "Oda leans on her broom. \"The bell? Ask the prior.\"".freeze
  NARRATED = "Oda leans on her broom and tells you to ask the prior about the bell.".freeze
  AT_THE_GATE = "The gatehouse is cold, its window barred.".freeze

  setup do
    @story = WorldSeed::Loader.load_file(Rails.root.join("lib/engine_sweep/worlds/a-bell-nobody-has-rung.yml"))
  end

  test "every line by place and then by person, each with the log's three controls, and the places of only drafts" do
    game, talked, gate = play_a_while
    opening = game.story.scenes.order(:id).first
    oda = Playthrough::Paragraph.replies(talked).sole.character

    get playthrough_story_so_far_path(game)

    assert_response :success
    assert_equal [ "Chapter Hall", "Gatehouse" ], css_select("section.story-place h2").map(&:text)
    hall = "section.story-place##{dom_id(opening.location, :story)}"
    assert_select "#{hall} h3.voice", 2
    assert_select "#{hall} h3.voice:first-of-type", "the narrator"
    assert_select "#{hall} h3.voice:last-of-type", "Oda"
    assert_select "#{hall} .story-line.drafted .turn", 2
    assert_select "#{hall} .story-line .line", SAID
    assert_select "#{hall} .story-line .turn", NARRATED
    assert_select "#{hall} .story-line .command", "> #{talked.typed}"
    assert_select "#{hall} p.only-drafts", "only drafts here"
    assert_select "#only_drafts a[href=?]", "##{dom_id(opening.location, :story)}", "Chapter Hall"
    assert_select "#only_drafts a[href=?]", "##{dom_id(gate.location, :story)}", "Gatehouse"
    assert_select ".story-line p.revision", text: "draft", count: 4

    paragraph = "footer.revise##{dom_id(gate, :paragraph)}"
    assert_select "#{paragraph} form[action=?] input[name=revision][value=kept]", playthrough_paragraph_revision_path(game, gate)
    assert_select "#{paragraph} details.edit textarea[name=text]", text: AT_THE_GATE
    assert_select "#{paragraph} details.rewrite textarea[name=text]", text: ""
    line = "footer.revise##{dom_id(talked, :"line_#{oda.id}")}"
    assert_select "#{line} form[action=?] input[name=revision][value=kept]", playthrough_line_revision_path(game, talked, oda)
    assert_select "#{line} details.edit textarea[name=text]", text: SAID
    assert_select "footer.revise form input[name=from][value=story_so_far]", count: 4 * 3, message: "every form comes back here"
    assert_select ".verdict", count: 0, message: "the verdict buttons are the log's"
  end

  test "an edit made from the page comes back to it, the owner's words in the draft's place and the draft folded beneath" do
    game, talked, = play_a_while
    oda = Playthrough::Paragraph.replies(talked).sole.character

    post playthrough_line_revision_path(game, talked, oda),
         params: { revision: "edited", text: "\"Ask the prior. Now go.\"", from: "story_so_far" }
    assert_redirected_to playthrough_story_so_far_path(game, anchor: dom_id(talked, :"line_#{oda.id}"))

    row = game.paragraphs.lines.sole
    assert_equal [ "edited", "\"Ask the prior. Now go.\"" ], [ row.revision, row.text ]
    follow_redirect!
    assert_select ".story-line:not(.drafted) ##{dom_id(row)}.line", "\"Ask the prior. Now go.\""
    assert_select "##{dom_id(row)} + p.revision", "edited"
    assert_select "##{dom_id(row)} + p.revision + details.draft summary", "what Oda said in the model's draft"
    assert_select "##{dom_id(row)} + p.revision + details.draft .draft-text", SAID
    assert_equal [ "Gatehouse" ], css_select("#only_drafts a").map(&:text), "the hall holds a line of the owner's now"
    assert_select "section.story-place p.only-drafts", 1

    post playthrough_paragraph_revision_path(game, talked), params: { revision: "rewritten", text: "Oda stands there and",
                                                                     from: "story_so_far" }
    follow_redirect!
    assert_select ".story-line .turn", "Oda stands there and"
    assert_select ".story-line .notice", /stops mid-sentence/
    assert_select "##{dom_id(talked, :paragraph)} details.rewrite summary.chosen", "rewrite"
  end

  test "a refusal from the page comes back to it in the engine's words, and the log's own controls still go to the log" do
    game, talked, = play_a_while

    post playthrough_paragraph_revision_path(game, talked), params: { revision: "rewritten", text: " ", from: "story_so_far" }
    assert_redirected_to playthrough_story_so_far_path(game, anchor: dom_id(talked, :paragraph))
    assert_match(/Those words were not kept/, flash[:alert])

    post playthrough_paragraph_revision_path(game, talked), params: { revision: "kept", from: "https://elsewhere.example" }
    assert_redirected_to playthrough_path(game, anchor: dom_id(talked, :paragraph))
  end

  test "only a game the owner plays and a model narrates has the page, and only that game links to it" do
    game = Playthrough::Session.begin!(@story).playthrough
    get playthrough_path(game)
    assert_select ".page-header .nav a[href=?]", playthrough_story_so_far_path(game), "your story so far"
    get root_path
    assert_select "a[href=?]", playthrough_story_so_far_path(game), "your story so far"

    invited = Playthrough::Session.begin!(@story, player: create(:player)).playthrough
    get playthrough_story_so_far_path(invited)
    assert_response :not_found
    get playthrough_path(invited)
    assert_select "a[href=?]", playthrough_story_so_far_path(invited), count: 0

    narrating = Playthrough::Session.begin!(@story, mode: "player_narrates").playthrough
    get playthrough_story_so_far_path(narrating)
    assert_response :not_found
    get playthrough_path(narrating)
    assert_select "a[href=?]", playthrough_story_so_far_path(narrating), count: 0
  end

  test "reading the page binds no browser to the game" do
    game = Playthrough::Session.begin!(@story).playthrough

    get playthrough_story_so_far_path(game)

    assert_nil session[:playthrough_token]
  end

  private

  # The opening and a conversation in the chapter hall, then a walk to the
  # gatehouse: four lines in two places.
  def play_a_while
    game = Playthrough::Session.begin!(@story).playthrough
    session = Playthrough::Session.new(game)
    EngineSweep.without_a_model do
      talked = replying(reply(:character, { "pre_thought" => "A visitor.", "pre_feeling" => "patient", "action" => SAID,
                                            "post_thought" => "She will not let it lie.", "post_feeling" => "dry",
                                            "inner_resolution" => "I will finish the floor.", "engine_action" => "none" }),
                        reply(:"interaction-narration", NARRATED)) { session.play("/talk Oda") }
      gate = replying(reply(:arrival, { "description" => AT_THE_GATE, "summary" => "Ilse walks to the gatehouse." })) do
        session.play("/move Gatehouse")
      end
      [ game, talked, gate ]
    end
  end

  def dom_id(...) = ActionView::RecordIdentifier.dom_id(...)
end
