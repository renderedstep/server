require "test_helper"
require "turbo/broadcastable/test_helper"

# A line to the Maker in the browser: typed into the play box, kept and drawn
# at once with no job, drawn under the turn it was said in with the waiting
# sentence or its answer, and pressed. The model and the letterbox are their
# own tests'; this is the page and the two routes.
class MakerLinesControllerTest < ActionDispatch::IntegrationTest
  include Turbo::Broadcastable::TestHelper

  Letterbox = Playthrough::MakerLine::Letterbox

  # The Maker is on: a letterbox is named, so the play page has the pane.
  setup do
    @game = create(:playthrough, :in_scene)
    @game.current_scene.update!(description: "The kitchen is warm and close.")
    @letterbox = Pathname.new(Dir.mktmpdir("letterbox"))
    @env = ENV.to_h.slice(Letterbox::VARIABLE, "FEEDBACK_COMMAND")
    ENV[Letterbox::VARIABLE] = @letterbox.to_s
  end

  teardown do
    [ Letterbox::VARIABLE, "FEEDBACK_COMMAND" ].each { |name| @env.key?(name) ? ENV[name] = @env[name] : ENV.delete(name) }
    FileUtils.remove_entry(@letterbox)
  end

  test "a // line is kept and drawn in the panel over the cable, and no turn is enqueued" do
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

    assert_equal [ Playthrough::MakerLine::THREAD ], streams.map { |s| s["target"] }
    streams.each do |drawn|
      assert_equal "append", drawn["action"]
      assert_includes drawn.to_html, "// a window over the stove"
      assert_includes drawn.to_html, Playthrough::MakerLine::WAITING
    end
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

  # The owner: "Why are my conversations with the maker inserted as turns in
  # the story and visible there? I don't like that." The story is the story.
  test "the story's log draws no maker line of any channel; the panel draws every one" do
    later = create(:scene, story: @game.story, location: @game.current_location, previous_scene: @game.current_scene,
                           description: "Rain starts on the yard.", typed: "wait")
    direction = create(:playthrough_maker_line, playthrough: @game, scene: @game.current_scene, text: "a window")
    chat = create(:playthrough_maker_line, :talk, playthrough: @game)
    seat = create(:playthrough_maker_line, :session, playthrough: @game)
    @game.update!(current_scene: later)

    get playthrough_path(@game)

    assert_select "#turn_log .maker-line", count: 0
    assert_select ".log .maker-line", count: 0
    assert_select "#turn_log", text: /a window/, count: 0
    assert_select ".maker-thread aside.maker-line", count: 3
    assert_select "##{direction.dom_id_in(:thread)}" do
      assert_select "p.maker-said", text: "// a window"
      assert_select "p.maker-waiting", text: /\A#{Regexp.escape(Playthrough::MakerLine::WAITING)}\s+Sent just now\.\z/
      assert_select "p.maker-waiting time[data-controller=since][datetime]"
    end
    assert_select "##{chat.dom_id_in(:thread)}", count: 1
    assert_select "##{seat.dom_id_in(:thread)}", count: 1
    assert_select "#turn_log .entry", text: /Rain starts on the yard\./
  end

  test "each kind of answer is drawn with its lead, its words, and only its own buttons" do
    expected = { "done" => [ "Undo", "Carry on" ], "clash" => [ "Keep old", "Take new", "Both" ],
                 "noted" => [], "queued" => [], "cannot" => [] }
    lines = Playthrough::MakerLine::ANSWERS.fetch("direction").to_h do |kind|
      [ kind, create(:playthrough_maker_line, kind.to_sym, playthrough: @game) ]
    end

    get playthrough_path(@game)

    lines.each do |kind, line|
      assert_select "##{line.dom_id_in(:thread)}[data-kind=?]", kind do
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
    places = [ line.dom_id_in(:thread) ]
    assert_equal places, streams.map { |stream| stream["target"] }
    assert_equal places, Nokogiri::HTML.fragment(response.body).css("turbo-stream").map { |s| s["target"] }
    streams.each do |stream|
      assert_equal "replace", stream["action"]
      assert_includes stream.to_html, "You chose: Undo."
      assert_includes stream.to_html, Playthrough::MakerLine::WAITING
    end

    get playthrough_path(@game)
    places.each do |place|
      assert_select "##{place}" do
        assert_select "form", count: 0
        assert_select "p.maker-pressed", text: "You chose: Undo."
        assert_select "p.maker-waiting", text: /Pressed just now\./
      end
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

  test "a press without Turbo lands back on the panel, open" do
    line = create(:playthrough_maker_line, :clash, playthrough: @game)

    post playthrough_maker_line_press_path(@game, line), params: { press: "both" }

    assert_redirected_to playthrough_path(@game, anchor: "maker_panel")
    assert_equal "both", line.reload.press
  end

  test "another game's line cannot be pressed through this one" do
    other = create(:playthrough_maker_line, :done)

    post playthrough_maker_line_press_path(@game, other), params: { press: "undo" }, as: :turbo_stream

    assert_response :not_found
    assert_nil other.reload.press
  end

  # THE MAKER PANE.

  test "the pane's thread draws every line of the game from either door, and the log none of them" do
    direction = create(:playthrough_maker_line, :done, playthrough: @game)
    chat = create(:playthrough_maker_line, :talk, playthrough: @game)
    seat = create(:playthrough_maker_line, :session, playthrough: @game)

    get playthrough_path(@game)

    assert_select "aside.maker-panel#maker_panel[data-controller=maker-panel]", count: 1 do
      assert_select "##{Playthrough::MakerLine::THREAD} > aside.maker-line", count: 3
      assert_select "##{direction.dom_id_in(:thread)} p.maker-said", text: "// there should be a window over the stove"
      assert_select "##{chat.dom_id_in(:thread)} p.maker-said", text: chat.text
      assert_select "##{seat.dom_id_in(:thread)} p.maker-seat-note", text: Playthrough::MakerLine::SEATS.dig("sit_down", :notice)
      assert_select "form[action=?] input[name=line]", playthrough_maker_lines_path(@game)
    end
    assert_select ".log aside.maker-line", count: 0
    assert_select "#turn_log .maker-panel", count: 0
    assert_select ".reader .maker-panel", count: 0
  end

  # The owner's call: the feedback button becomes the pane, so where there is
  # a pane its toggle takes the button's corner and there is no button.
  test "the pane's toggle takes the header's corner, and the feedback button is not drawn" do
    ENV["FEEDBACK_COMMAND"] = "/bin/true"

    get playthrough_path(@game)

    assert_select "header.page-header a.maker-toggle[href='#maker_panel'][aria-controls=maker_panel]", count: 1
    assert_select "#pocket_kit_feedback", count: 0
    assert_select ".pk-feedback", count: 0
  end

  test "a copy with no letterbox has no pane, keeps the feedback button, and takes no message" do
    ENV.delete(Letterbox::VARIABLE)
    ENV["FEEDBACK_COMMAND"] = "/bin/true"

    get playthrough_path(@game)
    assert_select ".maker-panel", count: 0
    assert_select ".maker-toggle", count: 0
    assert_select "header.page-header #pocket_kit_feedback dialog.pk-feedback-dialog", count: 1

    post playthrough_maker_lines_path(@game), params: { line: "hello", request_token: "t-1" }, as: :turbo_stream
    assert_response :not_found
    post playthrough_maker_seat_path(@game), params: { move: "sit_down", request_token: "t-1" }, as: :turbo_stream
    assert_response :not_found
    assert_equal 0, @game.maker_lines.count
  end

  test "the pane's form carries pocket-kit's device fields and its replay, empty until it is sent" do
    get playthrough_path(@game)

    assert_select "#maker_panel form.maker-say[data-action='maker-panel#describe']" do
      PocketKit::Feedback::DEVICE_FIELDS.each_key do |field|
        assert_select "input[type=hidden][name=?][value=''][data-maker-panel-target=device][data-field=?]",
                      "device[#{field}]", field.to_s
      end
      assert_select "input[type=hidden][name=replay][value=''][data-maker-panel-target=replay]"
    end
  end

  test "a message from the pane keeps the screen it was sent from, and posts it under context" do
    replays = Dir.mktmpdir("replays")
    directory = PocketKit.replay.directory
    PocketKit.replay.directory = replays
    replay = [ { "type" => 4, "timestamp" => 1, "data" => {} }, { "type" => 2, "timestamp" => 2, "data" => {} } ]

    post playthrough_maker_lines_path(@game),
         params: { line: "the box hides under the keyboard", request_token: "t-1", replay: replay.to_json,
                   device: { screen: "375x667", viewport: "375x524", visual_viewport: "375x346",
                             standalone: "true", color_scheme: "dark" } },
         as: :turbo_stream

    assert_response :success
    line = @game.maker_lines.sole
    context = line.context
    assert_equal({ "screen" => "375x667", "viewport" => "375x524", "visual_viewport" => "375x346",
                   "standalone" => "true", "color_scheme" => "dark" }, context.except("replay"))
    assert_equal File.join(replays, "#{context.dig('replay', 'id')}.json"), context.dig("replay", "path")
    assert_equal replay, JSON.parse(File.read(context.dig("replay", "path")))
    assert_equal "/pocket-kit/replays/#{context.dig('replay', 'id')}", context.dig("replay", "viewer")
    assert_equal context, JSON.parse(Letterbox.line_path(line).read)["context"]
  ensure
    PocketKit.replay.directory = directory
    FileUtils.remove_entry(replays) if replays
  end

  test "a // line from the command bar carries no context" do
    post playthrough_turns_path(@game), params: { command: "// a window", request_token: "t-1" }, as: :turbo_stream

    line = @game.maker_lines.sole
    assert_nil line.context
    assert_includes JSON.parse(Letterbox.line_path(line).read), "context"
    assert_nil JSON.parse(Letterbox.line_path(line).read)["context"]
  end

  test "a game somebody was invited to has no panel and takes no message" do
    game = create(:playthrough, :in_scene, player: create(:player))

    get playthrough_path(game)
    assert_select ".maker-panel", count: 0

    post playthrough_maker_lines_path(game), params: { line: "hello", request_token: "t-1" }, as: :turbo_stream
    assert_response :not_found
    post playthrough_maker_seat_path(game), params: { move: "sit_down", request_token: "t-1" }, as: :turbo_stream
    assert_response :not_found
    assert_equal 0, game.maker_lines.count
  end

  test "a message from the panel is a chat line, drawn in the thread only, with no turn" do
    streams = capture_turbo_stream_broadcasts(@game) do
      assert_no_enqueued_jobs only: NarrationJob do
        post playthrough_maker_lines_path(@game), params: { line: "  what if it rained?  ", request_token: "t-1" },
                                                  as: :turbo_stream
      end
    end

    line = @game.maker_lines.sole
    assert_response :success
    assert_equal [ "chat", "what if it rained?", "pending" ], [ line.channel, line.text, line.status ]
    assert_equal line.id.to_s, response.headers[TurnsController::MAKER_LINE_HEADER]
    assert_equal 0, @game.commands.count
    assert_equal [ ".request-token" ], Nokogiri::HTML.fragment(response.body).css("turbo-stream").map { |s| s["targets"] }

    drawn = streams.sole
    assert_equal [ "append", Playthrough::MakerLine::THREAD ], [ drawn["action"], drawn["target"] ]
    assert_includes drawn.to_html, "what if it rained?"
    assert_includes drawn.to_html, Playthrough::MakerLine::WAITING
  end

  test "a message from the panel that begins // is a direction, drawn in the panel and not the story" do
    streams = capture_turbo_stream_broadcasts(@game) do
      post playthrough_maker_lines_path(@game), params: { line: "// a window", request_token: "t-1" }, as: :turbo_stream
    end

    line = @game.maker_lines.sole
    assert_equal [ "direction", "a window" ], [ line.channel, line.text ]
    assert_equal [ Playthrough::MakerLine::THREAD ], streams.map { |s| s["target"] }
  end

  test "a blank message changes nothing" do
    post playthrough_maker_lines_path(@game), params: { line: "   ", request_token: "t-1" }

    assert_redirected_to playthrough_path(@game, anchor: "maker_panel")
    assert_equal 0, @game.maker_lines.count
  end

  # The owner's report of 2026-12-14: a second Send arrived blank, its 302 was
  # followed by Turbo as a visit to the page without `#maker_panel`, and the
  # pane came back shut. With script a blank message is answered in place.
  test "a blank message from the pane is answered in place, never with a redirect Turbo would visit" do
    post playthrough_maker_lines_path(@game), params: { line: "   ", request_token: "t-1" }, as: :turbo_stream

    assert_response :success
    assert_equal Mime[:turbo_stream], response.media_type
    assert_nil response.location
    assert_nil response.headers[TurnsController::MAKER_LINE_HEADER]
    assert_equal [ ".request-token" ], Nokogiri::HTML.fragment(response.body).css("turbo-stream").map { |s| s["targets"] }
    assert_equal 0, @game.maker_lines.count
  end

  test "a talk answer is its prose, and a proposal is a Make it so button beside Not yet" do
    talk = create(:playthrough_maker_line, :talk, playthrough: @game)
    quiet = create(:playthrough_maker_line, :talk, playthrough: @game, reply_proposal: nil)

    get playthrough_path(@game)

    assert_select "##{talk.dom_id_in(:thread)}[data-kind=talk]" do
      assert_select ".maker-talk p", text: talk.reply_words
      assert_select "input[type=submit]", count: 2
      assert_select "input[type=submit][value=?]", "Make it so: There is a narrow window over the stove."
      assert_select "input[type=submit][value=?]", "Not yet"
    end
    assert_select "##{quiet.dom_id_in(:thread)} input[type=submit]", count: 0
    assert_select ".log .maker-line", count: 0
  end

  test "Make it so submits the proposal as a new direction, which takes the ordinary path" do
    talk = create(:playthrough_maker_line, :talk, playthrough: @game)

    streams = capture_turbo_stream_broadcasts(@game) do
      assert_no_enqueued_jobs only: NarrationJob do
        post playthrough_maker_line_press_path(@game, talk), params: { press: "make_it_so" }, as: :turbo_stream
      end
    end

    assert_response :success
    made = @game.maker_lines.directions.sole
    assert_equal [ "There is a narrow window over the stove.", "pending", talk ], [ made.text, made.status, made.proposed_in ]
    assert_equal [ talk.dom_id_in(:thread), Playthrough::MakerLine::THREAD ], streams.map { |s| s["target"] }
    assert_includes streams.first.to_html, "You chose: Make it so."
    assert_includes streams.second.to_html, "// There is a narrow window over the stove."
  end

  test "Not yet decides nothing" do
    talk = create(:playthrough_maker_line, :talk, playthrough: @game)

    post playthrough_maker_line_press_path(@game, talk), params: { press: "not_yet" }, as: :turbo_stream

    assert_equal "not_yet", talk.reload.press
    assert_equal [ talk ], @game.maker_lines.to_a
    assert_includes response.body, "You chose: Not yet."
    assert_not_includes response.body, Playthrough::MakerLine::WAITING
  end

  test "an acknowledged press is drawn under what was chosen" do
    line = create(:playthrough_maker_line, :done, playthrough: @game, press: "undo", pressed_at: Time.current,
                                                  press_reply: "Undone: the kitchen has no window again.")

    get playthrough_path(@game)

    [ line.dom_id_in(:log), line.dom_id_in(:thread) ].each do |place|
      assert_select "##{place}" do
        assert_select "p.maker-pressed", text: "You chose: Undo."
        assert_select "p.maker-press-reply", text: "Undone: the kitchen has no window again."
        assert_select "p.maker-waiting", count: 0
      end
    end
  end

  test "the switch sits down, then stands up, each a notice in the thread, and a resend flips nothing" do
    get playthrough_path(@game)
    assert_select "##{Playthrough::MakerLine::SEAT} input[type=submit][value=?]", "Sit down"

    streams = capture_turbo_stream_broadcasts(@game) do
      post playthrough_maker_seat_path(@game), params: { move: "sit_down", request_token: "t-1" }, as: :turbo_stream
    end
    assert_response :success
    sat = @game.maker_lines.sole
    assert_equal [ "session", "sit_down", "posted" ], [ sat.channel, sat.text, sat.status ]
    assert_equal [ Playthrough::MakerLine::THREAD, Playthrough::MakerLine::SEAT ], streams.map { |s| s["target"] }
    assert_includes streams.first.to_html, Playthrough::MakerLine::SEATS.dig("sit_down", :notice)
    assert_includes streams.second.to_html, "Stand up"
    assert_includes response.body, "Stand up"

    post playthrough_maker_seat_path(@game), params: { move: "sit_down", request_token: "t-2" }, as: :turbo_stream
    assert_equal 1, @game.maker_lines.count

    post playthrough_maker_seat_path(@game), params: { move: "stand_up", request_token: "t-3" }, as: :turbo_stream
    assert_equal %w[sit_down stand_up], @game.maker_lines.order(:id).pluck(:text)

    get playthrough_path(@game)
    assert_select "##{Playthrough::MakerLine::SEAT} input[type=submit][value=?]", "Sit down"
    assert_select "##{Playthrough::MakerLine::THREAD} p.maker-seat-note", count: 2
    assert_select ".log aside.maker-line", count: 0
  end
end
