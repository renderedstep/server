require "test_helper"
require "open3"
require "tmpdir"
require "json"

# THE PLAY PAGE READS AS A BOOK, one block at a time (`reader_controller.js`).
#
# This drives the real controller in headless Chrome against the layout's real
# stylesheet, at the owner's iPhone width, on a stand-in play page with the
# markup `playthroughs/_turn_log` draws: a preface, turns in a `.log`, the box in
# the dock. Chrome does the multi-column layout the reader stands on, so what
# is asserted is what a browser actually paginated -- not arithmetic.
#
# The harness imports the controller STATICALLY, for the reason
# `viewport_pin_controller_test.rb` gives, and reports through a data attribute
# read out of `--dump-dom`. What it cannot do is iOS: no keyboard and no
# Safari. The CDP walk in the PR covers the viewport sizes; this pins the
# behaviour.
class ReaderControllerTest < ActiveSupport::TestCase
  CONTROLLER = Rails.root.join("app/javascript/controllers/reader_controller.js")
  LAYOUT = Rails.root.join("app/views/layouts/application.html.erb")
  LONG = ([ "The lamp gutters and the row is quiet. " * 6 ] * 5).join("\n\n").freeze

  setup do
    @chrome = %w[chromium chromium-browser google-chrome].lazy.map { |c| `command -v #{c} 2>/dev/null`.strip }.find(&:present?)
    skip "no headless Chrome on this machine" unless @chrome
  end

  test "it opens on the newest block's first page, and every block starts a page" do
    result = run_harness
    assert_operator result["total"], :>, 4, "a long turn should run over several pages: #{result}"
    assert_equal result["starts"].uniq, result["starts"], "two blocks share a page: #{result}"
    assert_equal result["starts"].last, result["opened"], "did not open on the newest block: #{result}"
    assert_equal "#{result['opened'] + 1} / #{result['total']}", result["marker"]
    assert result["newestHiddenAtNewest"], "the jump to the newest is offered on the newest block"
  end

  test "the long turn breaks between its paragraphs and keeps every character" do
    result = run_harness
    assert_equal LONG, result["longText"]
    assert_equal 5, result["paras"]
    assert result["parasWhole"], "a paragraph that fits a page was split across two: #{result}"
  end

  test "arrows page only when the box is not focused, and the controls move too" do
    result = run_harness
    assert_equal result["opened"], result["afterArrowInBox"], "an arrow typed in the box turned the page"
    assert_equal result["opened"] - 1, result["afterArrowLeft"]
    assert_equal result["opened"], result["afterPageDown"]
    assert_equal 0, result["afterHome"]
    refute result["newestHiddenAtStart"], "no way back to the newest page from the start"
    assert_equal result["starts"].last, result["afterNewest"]
    assert_equal result["opened"] - 1, result["afterBackControl"]
  end

  test "a new block opens when the reader is on the newest, and streamed prose stays on its page" do
    result = run_harness
    assert_equal result["pendingStart"], result["afterPending"], "the turn in flight did not open: #{result}"
    assert_equal result["pendingStart"], result["afterStream"], "streamed prose moved the reader: #{result}"
    assert_operator result["streamPages"], :>, 1, "the streamed prose should run on to a second page"
  end

  test "the dock is there on the newest turn only, and its room goes to the pages" do
    result = run_harness
    assert result["dockAtNewest"], "no box on the newest turn: #{result}"
    refute result["dockOnEarlier"], "the box is offered on an earlier turn: #{result}"
    assert result["boxLetGo"], "the hidden box kept focus"
    assert result["pagesGrew"], "the pages did not take the dock's room: #{result}"
    assert_equal "scene_1", result["earlierKept"], "the reflow moved the reader off the turn: #{result}"
    assert_equal 1, result["arrowWhileHidden"], "an arrow did not turn the page with the box hidden"
    assert result["dockAfterNewest"], "the jump to the newest did not bring the box back"
    assert result["pagesBack"], "the pages did not give the room back: #{result}"
    assert result["dockOnOpeningPreface"], "a game with only its opening hid the box on the preface"
  end

  test "a shorter page keeps the reader on the paragraph they were reading" do
    result = run_harness
    assert result["anchorKept"], "resizing lost the reader's place: #{result}"
  end

  private

  def run_harness
    @result ||= Dir.mktmpdir do |dir|
      FileUtils.cp(CONTROLLER, File.join(dir, "controller.js"))
      File.write(File.join(dir, "stimulus.js"), "export class Controller { constructor(element) { this.element = element } }\n")
      File.write(File.join(dir, "index.html"), harness)

      out, err, status = Open3.capture3(@chrome, "--headless", "--no-sandbox", "--disable-gpu", "--hide-scrollbars",
        "--allow-file-access-from-files", "--window-size=375,524",
        "--virtual-time-budget=5000", "--dump-dom", "file://#{dir}/index.html")
      assert status.success?, err
      raw = out[/data-result="([^"]*)"/, 1]
      assert raw, "harness reported nothing: #{err.lines.last(5).join}"
      result = JSON.parse(CGI.unescapeHTML(raw))
      flunk "harness failed: #{result['error']}" if result["error"]
      result
    end
  end

  # The layout's own stylesheet, so the pages are laid out by the rules the
  # play page ships.
  def stylesheet
    LAYOUT.read[%r{<style>\s*:root \{ color-scheme: dark; \}.*?</style>}m].tap do |css|
      assert css, "could not find the layout's stylesheet"
    end
  end

  def entry(key, typed, text)
    %(<div class="entry" data-reader-key="#{key}"><div class="said"><p class="command">&gt; #{typed}</p>) +
      %(<div class="turn">#{ERB::Util.html_escape(text)}</div></div></div>)
  end

  def harness
    <<~HTML
      <!doctype html>
      <meta name="viewport" content="width=device-width,initial-scale=1">
      <script type="importmap">{"imports":{"@hotwired/stimulus":"./stimulus.js"}}</script>
      #{stylesheet}
      <main>
        <div class="reader" id="reader">
          <div id="turn_log">
            <div class="reader-pages"><div class="reader-flow">
              <div class="preface" data-reader-block="preface">It is morning in the miners' row.</div>
              <hr class="preface-rule">
              <div class="log" id="log_entries">
                #{entry('scene_1', 'look', 'You wake at the kitchen table.')}
                #{entry('scene_2', 'look at my hand', LONG)}
                #{entry('scene_3', 'wait', 'You wait. The bowl cools in front of you.')}
              </div>
              <p class="place">You are in The Marsh Kitchen.</p>
            </div></div>
            <div class="reader-dock"><form class="ask"><input type="text" name="command" id="box"></form></div>
          </div>
          <nav class="reader-bar" hidden>
            <button type="button" class="reader-back">&lsaquo;</button><span class="reader-marker"></span>
            <button type="button" class="reader-newest" hidden>newest</button><button type="button" class="reader-forward">&rsaquo;</button>
          </nav>
        </div>
      </main>
      <script type="module">
        import Reader from "./controller.js"
        // Under `--virtual-time-budget` headless Chrome draws no frames, so a
        // frame callback never comes; the reader's batching is not what is
        // tested here, so a frame is a timer.
        window.requestAnimationFrame = (callback) => setTimeout(callback, 0)
        window.cancelAnimationFrame = (handle) => clearTimeout(handle)
        const settle = () => new Promise((r) => setTimeout(r, 50))
        const out = {}
        try {
          const reader = new Reader(document.getElementById("reader"))
          reader.connect()
          await settle()
          const flow = () => document.querySelector(".reader-flow")
          const page = () => reader.page
          const key = (target, k) => target.dispatchEvent(new KeyboardEvent("keydown", { key: k, bubbles: true, cancelable: true }))
          const newestHidden = () => document.querySelector(".reader-newest").hidden

          out.total = reader.total
          out.starts = reader.starts
          out.opened = page()
          out.marker = document.querySelector(".reader-marker").textContent
          out.newestHiddenAtNewest = newestHidden()

          const long = document.querySelector('[data-reader-key="scene_2"] .turn')
          out.longText = long.textContent
          const paras = [ ...long.querySelectorAll(".para") ]
          out.paras = paras.length
          out.parasWhole = paras.every((p) => p.getClientRects().length === 1 || p.getBoundingClientRect().height > flow().clientHeight)

          const box = document.getElementById("box")
          box.focus()
          key(box, "ArrowLeft")
          out.afterArrowInBox = page()
          box.blur()
          key(document.body, "ArrowLeft")
          out.afterArrowLeft = page()
          key(document.body, "PageDown")
          out.afterPageDown = page()
          key(document.body, "Home")
          out.afterHome = page()
          out.newestHiddenAtStart = newestHidden()
          document.querySelector(".reader-newest").hidden || reader.newest()
          out.afterNewest = page()
          reader.back()
          out.afterBackControl = page()
          reader.forward()

          // A turn in flight, then its prose in batches.
          flow().insertAdjacentHTML("beforeend",
            '<p class="command" data-reader-block="pending">&gt; open the door</p><div class="turn cursor" id="stream"></div>')
          await settle()
          out.afterPending = page()
          out.pendingStart = reader.starts.at(-1)
          const stream = document.getElementById("stream")
          for (const chunk of #{LONG.to_json}.match(/[\\s\\S]{1,60}/g)) {
            stream.append(document.createTextNode(chunk))
            await settle()
          }
          out.afterStream = page()
          out.streamPages = reader.total - reader.starts.at(-1)

          // The dock on the newest turn only, its height given to the pages.
          const dock = document.querySelector(".reader-dock")
          const docked = () => getComputedStyle(dock).display !== "none"
          out.dockAtNewest = docked()
          const tall = flow().clientHeight
          box.focus()
          reader.show(reader.starts[1])
          await settle()
          out.dockOnEarlier = docked()
          out.boxLetGo = document.activeElement !== box
          out.pagesGrew = flow().clientHeight > tall
          out.earlierKept = reader.keys[reader.blockAt(page())]
          const before = page()
          key(document.body, "ArrowRight")
          out.arrowWhileHidden = page() - before
          reader.newest()
          await settle()
          out.dockAfterNewest = docked()
          out.pagesBack = flow().clientHeight === tall

          // Read the second paragraph of the long turn, then shrink the pages.
          const second = paras[2]
          reader.show(reader.pageOf(second))
          const anchor = reader.position.anchor
          document.querySelector(".reader-pages").style.flex = "0 0 160px"
          await settle()
          out.anchorKept = Boolean(anchor) && reader.pageOf(anchor) === page()

          // A game with nothing but its opening: the preface is not behind.
          document.querySelector(".reader-pages").style.flex = ""
          for (const gone of document.querySelectorAll('[data-reader-key="scene_2"], [data-reader-key="scene_3"], [data-reader-block="pending"], #stream')) gone.remove()
          await settle()
          reader.show(0)
          await settle()
          out.dockOnOpeningPreface = docked()
        } catch (error) {
          out.error = String(error && error.stack || error)
        }
        document.body.dataset.result = JSON.stringify(out)
      </script>
    HTML
  end
end
