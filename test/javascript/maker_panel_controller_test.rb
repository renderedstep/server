require "test_helper"
require "open3"
require "tmpdir"
require "json"

# THE MAKER PANE STAYS ON THE SCREEN WITH THE IPHONE KEYBOARD UP
# (`maker_panel_controller.js#fit`).
#
# The owner, typing in the pane in the home-screen app: "It's scrolling all
# the way up so that the text input is at the top of the screen". There the
# keyboard shrinks the layout viewport with the visible area (375x346 both)
# after iOS has scrolled the document to show the box, so `innerHeight -
# visualViewport.height` measured no keyboard and the pane stayed at the
# layout top, above the screen, with only its box showing.
#
# This drives the real controller in headless Chrome against the layout's real
# stylesheet, the way `reader_controller_test.rb` drives the reader: a static
# import, a stand-in `Controller` with the targets set by hand, and iOS's
# numbers -- `visualViewport`, `innerHeight` and the pointer -- supplied by
# stubs, since headless Chrome has no keyboard. It pins the arithmetic, not
# Safari. The paged reader, which puts the document back at its top, is not
# on this page: this is the pane on its own, as if iOS kept the scroll.
class MakerPanelControllerTest < ActiveSupport::TestCase
  CONTROLLER = Rails.root.join("app/javascript/controllers/maker_panel_controller.js")
  LAYOUT = Rails.root.join("app/views/layouts/application.html.erb")
  TALL = 524
  KEYBOARD = 178
  SCROLL = 170

  setup do
    @chrome = %w[chromium chromium-browser google-chrome].lazy.map { |c| `command -v #{c} 2>/dev/null`.strip }.find(&:present?)
    skip "no headless Chrome on this machine" unless @chrome
  end

  test "in a tab, the keyboard pans the visible area and the pane follows it" do
    assert_on_screen run_harness["panned"]
  end

  test "in the home-screen app, the layout viewport shrinks too and the pane still follows" do
    assert_on_screen run_harness["resized"]
  end

  test "with a mouse, a shorter window is not a keyboard and an offset past it is ignored" do
    assert_equal 0, run_harness["desktop"]["top"]
  end

  # THE PANE STAYS OPEN WHEN SEND ARRIVES TWICE. The owner on 2026-12-14:
  # "Why does the maker sidebar close when I submit text here?" The server log
  # had one tap on Send arrive as two submits in the same second, the second
  # after the answer had cleared the box. That blank one was answered with a
  # redirect, Turbo visited the page without `#maker_panel`, and the pane came
  # back shut. A blank box is now stopped before Turbo reads the form
  # (`maker_panel_controller.js#describe`); a box with words in it still goes.
  test "a blank box is not sent, so a second Send after the box cleared leaves the pane open" do
    sent = run_harness["sent"]
    assert_equal false, sent["withWords"]["prevented"], "a message with words in it was stopped: #{sent}"
    assert_equal "375x667", sent["withWords"]["screen"], "the message did not carry its screen: #{sent}"
    assert_equal true, sent["blank"]["prevented"], "a blank box was let through to Turbo: #{sent}"
    assert_equal true, sent["spaces"]["prevented"], "a box of spaces was let through to Turbo: #{sent}"
    assert sent["open"], "the pane shut on a send: #{sent}"
  end

  private

  # The pane is the visible area, and its box sits at the foot, above the keyboard.
  def assert_on_screen(shape)
    visible = TALL - KEYBOARD
    assert_equal [ SCROLL, visible ], [ shape["top"], shape["height"] ], "the pane is not the visible area: #{shape}"
    assert_operator shape["fieldBottom"] - SCROLL, :<=, visible, "the box is under the keyboard: #{shape}"
    assert_operator shape["fieldTop"] - SCROLL, :>, visible / 2, "the box is not at the foot of the pane: #{shape}"
  end

  def run_harness
    @result ||= Dir.mktmpdir do |dir|
      FileUtils.cp(CONTROLLER, File.join(dir, "controller.js"))
      File.write(File.join(dir, "stimulus.js"), "export class Controller { constructor(element) { this.element = element } }\n")
      File.write(File.join(dir, "index.html"), harness)

      out, err, status = Open3.capture3(@chrome, "--headless", "--no-sandbox", "--disable-gpu", "--hide-scrollbars",
        "--allow-file-access-from-files", "--window-size=375,#{TALL}",
        "--virtual-time-budget=3000", "--dump-dom", "file://#{dir}/index.html")
      assert status.success?, err
      raw = out[/data-result="([^"]*)"/, 1]
      assert raw, "harness reported nothing: #{err.lines.last(5).join}"
      result = JSON.parse(CGI.unescapeHTML(raw))
      flunk "harness failed: #{result['error']}" if result["error"]
      result
    end
  end

  def stylesheet
    LAYOUT.read[%r{<style>\s*:root \{ color-scheme: dark; \}.*?</style>}m].tap do |css|
      assert css, "could not find the layout's stylesheet"
    end
  end

  def harness
    <<~HTML
      <!doctype html>
      <meta name="viewport" content="width=device-width,initial-scale=1">
      <script type="importmap">{"imports":{"@hotwired/stimulus":"./stimulus.js"}}</script>
      #{stylesheet}
      <aside class="maker-panel" id="maker_panel" tabindex="-1">
        <div class="maker-pane-head"><h2>The Maker</h2></div>
        <div class="maker-thread" id="thread"><p class="empty maker-empty">Nothing said yet.</p></div>
        <form class="maker-say" action="javascript:void(0)"><input type="hidden" name="device[screen]" id="device_screen"><input type="text" id="maker_line_field"><input type="submit" value="Send"></form>
      </aside>
      <script type="module">
        import Pane from "./controller.js"
        const out = {}
        try {
          const ios = { inner: #{TALL}, height: #{TALL}, top: 0, fine: false }
          const viewport = new EventTarget()
          Object.defineProperties(viewport, {
            height: { get: () => ios.height },
            offsetTop: { get: () => ios.top }
          })
          Object.defineProperty(window, "visualViewport", { configurable: true, get: () => viewport })
          Object.defineProperty(window, "innerHeight", { configurable: true, get: () => ios.inner })
          const media = window.matchMedia.bind(window)
          window.matchMedia = (query) => query.includes("pointer: fine") ? { matches: ios.fine } : media(query)

          const element = document.getElementById("maker_panel")
          const field = document.getElementById("maker_line_field")
          const pane = new Pane(element)
          Object.assign(pane, {
            hasFieldTarget: true, fieldTarget: field,
            hasThreadTarget: true, threadTarget: document.getElementById("thread"),
            hasRejectedTarget: false, hasReplayTarget: false, deviceTargets: []
          })
          pane.connect()
          pane.open({ focus: false })

          const shape = (changes) => {
            field.focus({ preventScroll: true })
            Object.assign(ios, changes)
            viewport.dispatchEvent(new Event("resize"))
            viewport.dispatchEvent(new Event("scroll"))
            const rect = element.getBoundingClientRect()
            const box = field.getBoundingClientRect()
            const result = { top: Math.round(rect.top), height: Math.round(rect.height), fieldTop: Math.round(box.top), fieldBottom: Math.round(box.bottom) }
            field.blur()
            Object.assign(ios, { inner: #{TALL}, height: #{TALL}, top: 0, fine: false })
            viewport.dispatchEvent(new Event("resize"))
            return result
          }
          const visible = #{TALL - KEYBOARD}
          out.panned = shape({ height: visible, top: #{SCROLL} })
          out.resized = shape({ inner: visible, height: visible, top: #{SCROLL} })
          out.desktop = shape({ inner: visible, height: visible, top: #{SCROLL}, fine: true })

          // Sending: the action as Stimulus calls it, on the form's own submit,
          // which runs before Turbo's listener on the document reads the form.
          const form = element.querySelector("form.maker-say")
          const screen = document.getElementById("device_screen")
          screen.dataset.field = "screen"
          Object.assign(pane, { deviceTargets: [ screen ] })
          window.PocketKit = { describeDevice: () => ({ screen: "375x667" }), replayEvents: () => null }
          form.addEventListener("submit", (event) => pane.describe(event))
          const submit = (words) => {
            field.value = words
            screen.value = ""
            const event = new SubmitEvent("submit", { bubbles: true, cancelable: true })
            form.dispatchEvent(event)
            return { prevented: event.defaultPrevented, screen: screen.value }
          }
          out.sent = { withWords: submit("Why does the pane close?"), blank: submit(""), spaces: submit("   "),
                       open: element.hasAttribute("data-open") }
        } catch (error) {
          out.error = String(error && error.stack || error)
        }
        document.body.dataset.result = JSON.stringify(out)
      </script>
    HTML
  end
end
