require "test_helper"
require "open3"
require "tmpdir"
require "json"

# ENTER SENDS A WHOLE COMMAND AND COMPLETES ONLY PART OF ONE
# (`slash_controller.js#navigate`, `#exact`).
#
# A playtest found Enter always took the menu's first row: `/inspect candle`,
# with "candle stand", "candle stub" and "candle" all here, became
# `/inspect candle stand` -- a different act -- and `/wait` became `/wait `
# and was not sent. This drives the real controller in headless Chrome the way
# `maker_panel_controller_test.rb` does: a static import, a stand-in
# `Controller`, the targets set by hand, and a key event handed to the action
# Stimulus would call. "Sent" is an Enter the controller let through.
class SlashControllerTest < ActiveSupport::TestCase
  CONTROLLER = Rails.root.join("app/javascript/controllers/slash_controller.js")

  MENU = {
    verbs: %w[go take inspect wait].map { |word| { word: word, hint: "#{word} something" } },
    targets: {
      "go" => [ "the stair" ],
      "take" => [ "candle stand", "candle stub", "candle" ],
      "inspect" => [ "candle stand", "candle stub", "candle" ],
      "wait" => [ "" ]
    }
  }.freeze

  setup do
    @chrome = %w[chromium chromium-browser google-chrome].lazy.map { |c| `command -v #{c} 2>/dev/null`.strip }.find(&:present?)
    skip "no headless Chrome on this machine" unless @chrome
  end

  test "a name typed in full is sent, not completed to a longer name that starts with it" do
    assert_equal({ "sent" => true, "value" => "/inspect candle" }, run_harness["exactName"])
  end

  test "a whole name in another case or with a trailing space is still sent" do
    assert_equal({ "sent" => true, "value" => "/inspect Candle " }, run_harness["exactNameLoose"])
  end

  test "a verb that names nothing is sent as typed" do
    assert_equal({ "sent" => true, "value" => "/wait" }, run_harness["wait"])
  end

  test "part of a name is completed to the first that matches, and not sent" do
    assert_equal({ "sent" => false, "value" => "/inspect candle stand" }, run_harness["prefix"])
  end

  test "a verb that takes a name completes to the verb and its names, and is not sent" do
    assert_equal({ "sent" => false, "value" => "/take ", "open" => true }, run_harness["bareVerb"])
  end

  test "a row the player arrowed to is the one Enter takes, even past a whole name" do
    assert_equal({ "sent" => false, "value" => "/inspect candle stub" }, run_harness["arrowed"])
  end

  test "Enter on a name accepted a moment ago sends it" do
    assert_equal({ "sent" => true, "value" => "/go the stair" }, run_harness["accepted"])
  end

  private

  def run_harness
    @result ||= Dir.mktmpdir do |dir|
      FileUtils.cp(CONTROLLER, File.join(dir, "controller.js"))
      File.write(File.join(dir, "stimulus.js"), "export class Controller { constructor(element) { this.element = element } }\n")
      File.write(File.join(dir, "index.html"), harness)

      out, err, status = Open3.capture3(@chrome, "--headless", "--no-sandbox", "--disable-gpu", "--hide-scrollbars",
        "--allow-file-access-from-files", "--window-size=375,667",
        "--virtual-time-budget=3000", "--dump-dom", "file://#{dir}/index.html")
      assert status.success?, err
      raw = out[/data-result="([^"]*)"/, 1]
      assert raw, "harness reported nothing: #{err.lines.last(5).join}"
      result = JSON.parse(CGI.unescapeHTML(raw))
      flunk "harness failed: #{result['error']}" if result["error"]
      result
    end
  end

  def harness
    <<~HTML
      <!doctype html>
      <script type="importmap">{"imports":{"@hotwired/stimulus":"./stimulus.js"}}</script>
      <div class="ask" id="ask">
        <input type="text" id="command">
        <ul class="slash-menu" id="slash_menu" hidden></ul>
      </div>
      <script type="module">
        import Slash from "./controller.js"
        const out = {}
        try {
          const input = document.getElementById("command")
          const slash = new Slash(document.getElementById("ask"))
          Object.assign(slash, {
            inputTarget: input, menuTarget: document.getElementById("slash_menu"), hasMenuTarget: true,
            menuValue: #{MENU.to_json}
          })
          slash.connect()

          const key = (name) => {
            const event = { key: name, prevented: false, preventDefault() { this.prevented = true } }
            slash.navigate(event)
            return event
          }
          // What the box holds after typing `typed`, an optional arrow, and Enter.
          const enter = (typed, arrows = 0) => {
            input.value = typed
            slash.refresh()
            for (let i = 0; i < arrows; i++) key("ArrowDown")
            const event = key("Enter")
            return { sent: !event.prevented, value: input.value }
          }

          out.exactName = enter("/inspect candle")
          out.exactNameLoose = enter("/inspect Candle ")
          out.wait = enter("/wait")
          out.prefix = enter("/inspect cand")
          out.bareVerb = { ...enter("/take"), open: !document.getElementById("slash_menu").hidden }
          out.arrowed = enter("/inspect candle", 1)

          input.value = "/go the"
          slash.refresh()
          key("Enter")
          out.accepted = enter(input.value)
        } catch (error) {
          out.error = String(error && error.stack || error)
        }
        document.body.dataset.result = JSON.stringify(out)
      </script>
    HTML
  end
end
