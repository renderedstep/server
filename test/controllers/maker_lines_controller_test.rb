require "test_helper"
require "turbo/broadcastable/test_helper"

# A line to the Maker in the browser: typed into the play box, kept and drawn
# at once with no job, drawn under the turn it was said in with the waiting
# sentence or its answer, and pressed. The model and the letterbox are their
# own tests'; this is the page and the two routes.
class MakerLinesControllerTest < ActionDispatch::IntegrationTest
  include Turbo::Broadcastable::TestHelper

  setup do
    @game = create(:playthrough, :in_scene)
    @game.current_scene.update!(description: "The kitchen is warm and close.")
  end

  test "a // line is kept and drawn over the cable, and no turn is enqueued" do
    streams = capture_turbo_stream_broadcasts(@game) do
      assert_no_enqueued_jobs only: NarrationJob do
        post playthrough_turns_path(@game), params: { command: "// a window over the stove", request_token: "t-1" },
                                            as: :turbo_stream
      end
    end

    line = @game.maker_lines.sole
    assert_response :success
    assert_equal line.id.to_s, response.headers[TurnsController::MAKER_LINE_HEADER]
    assert_equal 0, @game.commands.count
    assert_equal [ ".request-token" ], Nokogiri::HTML.fragment(response.body).css("turbo-stream").map { |s| s["targets"] }

    drawn = streams.sole
    assert_equal "append", drawn["action"]
    assert_equal Playthrough::MakerLine::LOG, drawn["target"]
    assert_includes drawn.to_html, "// a window over the stove"
    assert_includes drawn.to_html, Playthrough::MakerLine::WAITING
  end

  test "a resend of the same // submit is drawn once" do
    post playthrough_turns_path(@game), params: { command: "// a window", request_token: "t-1" }, as: :turbo_stream

    resent = capture_turbo_stream_broadcasts(@game) do
      post playthrough_turns_path(@game), params: { command: "// a window", request_token: "t-1" }, as: :turbo_stream
    end
    assert_empty resent
    assert_equal 1, @game.maker_lines.count
  end

  test "an ordinary line still answers with no maker header" do
    post playthrough_turns_path(@game), params: { command: "look", request_token: "t-1" }, as: :turbo_stream

    assert_nil response.headers[TurnsController::MAKER_LINE_HEADER]
  end

  test "the log draws a waiting line under the turn it was said in, in its own face" do
    later = create(:scene, story: @game.story, location: @game.current_location, previous_scene: @game.current_scene,
                           description: "Rain starts on the yard.", typed: "wait")
    create(:playthrough_maker_line, playthrough: @game, scene: @game.current_scene, text: "a window")
    @game.update!(current_scene: later)

    get playthrough_path(@game)

    assert_select ".log aside.maker-line", count: 1 do
      assert_select "p.maker-said", text: "// a window"
      assert_select "p.maker-waiting", text: Playthrough::MakerLine::WAITING
      assert_select "form", count: 0
    end
    body = response.body
    assert_operator body.index("The kitchen is warm and close."), :<, body.index("// a window")
    assert_operator body.index("// a window"), :<, body.index("Rain starts on the yard.")
  end

  test "each kind of answer is drawn with its lead, its words, and only its own buttons" do
    expected = { "done" => [ "Undo", "Carry on" ], "clash" => [ "Keep old", "Take new", "Both" ],
                 "noted" => [], "queued" => [], "cannot" => [] }
    lines = Playthrough::MakerLine::KINDS.to_h { |kind| [ kind, create(:playthrough_maker_line, kind.to_sym, playthrough: @game) ] }

    get playthrough_path(@game)

    lines.each do |kind, line|
      assert_select "##{ActionView::RecordIdentifier.dom_id(line)}[data-kind=?]", kind do
        assert_select "p.maker-waiting", count: 0
        assert_select "p", text: /#{Regexp.escape(Playthrough::MakerLine::LEADS.fetch(kind))}/
        assert_select "*", text: /#{Regexp.escape(line.reply_words)}/
        assert_select "blockquote.maker-quote", text: line.reply_quote if line.reply_quote
        assert_select ".sheet-actions input[type=submit]", count: expected.fetch(kind).size
        expected.fetch(kind).each { |label| assert_select "input[type=submit][value=?]", label }
      end
    end
  end

  test "a press is kept on the line, redrawn in place, and its buttons are gone" do
    line = create(:playthrough_maker_line, :done, playthrough: @game)

    streams = capture_turbo_stream_broadcasts(@game) do
      post playthrough_maker_line_press_path(@game, line), params: { press: "undo" }, as: :turbo_stream
    end

    assert_response :success
    assert_equal "undo", line.reload.press
    assert_equal [ ActionView::RecordIdentifier.dom_id(line) ], streams.map { |stream| stream["target"] }
    assert_equal "replace", streams.sole["action"]
    assert_includes streams.sole.to_html, "You chose: Undo."

    get playthrough_path(@game)
    assert_select "##{ActionView::RecordIdentifier.dom_id(line)}" do
      assert_select "form", count: 0
      assert_select "p.maker-pressed", text: "You chose: Undo."
    end
  end

  test "a press the answer does not offer, or a second press, is refused and changes nothing" do
    line = create(:playthrough_maker_line, :done, playthrough: @game)

    post playthrough_maker_line_press_path(@game, line), params: { press: "keep_old" }, as: :turbo_stream
    assert_response :conflict
    assert_nil line.reload.press

    post playthrough_maker_line_press_path(@game, line), params: { press: "carry_on" }, as: :turbo_stream
    post playthrough_maker_line_press_path(@game, line), params: { press: "undo" }, as: :turbo_stream
    assert_response :conflict
    assert_equal "carry_on", line.reload.press
  end

  test "a press without Turbo lands back on the line" do
    line = create(:playthrough_maker_line, :clash, playthrough: @game)

    post playthrough_maker_line_press_path(@game, line), params: { press: "both" }

    assert_redirected_to playthrough_path(@game, anchor: ActionView::RecordIdentifier.dom_id(line))
    assert_equal "both", line.reload.press
  end

  test "another game's line cannot be pressed through this one" do
    other = create(:playthrough_maker_line, :done)

    post playthrough_maker_line_press_path(@game, other), params: { press: "undo" }, as: :turbo_stream

    assert_response :not_found
    assert_nil other.reload.press
  end
end
