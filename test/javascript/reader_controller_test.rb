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
# Safari. The keyboard is stood in for by a stubbed `visualViewport`, shorter
# than the window and panned down inside it, which is what iOS reports in a
# tab -- and, for the home-screen app, a stubbed `innerHeight` that shrinks
# with it and a `scrollY` iOS has moved; the CDP walk in the PR covers the
# viewport sizes; this pins the behaviour.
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

  # The owner on an iPhone: "When I start typing the whole screen scrolls away
  # and the paging shows an extra page that isn't there if I stop typing". The
  # keyboard is 178px of the layout viewport (524 less 346 on his phone, and
  # the same 178px of whatever headless Chrome's window gives), with the visual
  # viewport panned down by as much, then 44px more as the predictive bar comes.
  test "the keyboard keeps the pages: no extra page, no move, and the same page after" do
    result = run_harness
    before = result["keyboardBefore"]
    assert_equal before, result["keyboardUp"].slice("total", "page", "scrollLeft", "flowHeight"),
      "the keyboard laid the book out again: #{result}"
    assert_equal before, result["keyboardTaller"].slice("total", "page", "scrollLeft", "flowHeight"),
      "a taller keyboard laid the book out again: #{result}"
    assert_equal before, result["keyboardDown"].slice("total", "page", "scrollLeft", "flowHeight"),
      "the book did not come back as it was: #{result}"
    assert_equal "#{before['page'] + 1} / #{before['total']}", result["keyboardUp"]["marker"]

    up = result["keyboardUp"]
    assert_equal [ up["visibleTop"], up["visibleHeight"] ], [ up["shellTop"], up["shellHeight"] ],
      "the shell is not the visible area: #{result}"
    assert up["dockShown"], "the box went with the keyboard up: #{result}"
    assert_operator up["dockBottom"], :<=, up["visibleTop"] + up["visibleHeight"], "the box is under the keyboard: #{result}"
    assert_operator up["pagesBottom"], :<=, up["dockTop"], "the page runs under the box: #{result}"
    assert_operator up["pagesTop"], :>=, up["visibleTop"], "the page starts off the top of the screen: #{result}"
    assert_equal 0, up["documentScroll"], "the document scrolled: #{result}"
    assert up["pagesScroll"], "the rest of the held page cannot be reached: #{result}"
    refute result["keyboardDown"]["held"], "the hold outlived the keyboard: #{result}"
  end

  # The owner, in the home-screen app after the test above shipped: "It's
  # scrolling all the way up so that the text input is at the top of the
  # screen". There the layout viewport shrinks with the visible area (375x346
  # both), so `innerHeight - height` measured no keyboard: no hold, and the
  # shell left at the layout top while iOS had scrolled the document 301px.
  test "the home-screen app's keyboard keeps the pages, and the box just above it" do
    result = run_harness
    before = result["resizedBefore"]
    [ result["resized"], result["resizedRefused"] ].each do |up|
      assert up["held"], "the keyboard was not taken for one: #{up}"
      assert_equal before, up.slice("total", "page", "scrollLeft", "flowHeight"), "the keyboard laid the book out again: #{up}"
      assert_equal [ 0, up["visibleHeight"] ], [ up["shellTop"], up["shellHeight"] ], "the shell is not the visible area: #{up}"
      assert_operator up["dockBottom"], :<=, up["visibleHeight"], "the box is under the keyboard: #{up}"
      assert_operator up["dockTop"], :>, up["visibleHeight"] / 2, "the box is not at the foot of the screen: #{up}"
      assert_operator up["pagesTop"], :>=, 0, "the page starts off the top of the screen: #{up}"
      assert_operator up["pagesBottom"], :<=, up["dockTop"], "the page runs under the box: #{up}"
      assert_equal before, up["down"], "the book did not come back as it was: #{up}"
    end
    assert_operator result["resized"]["reveal"], :>, 0, "iOS had nothing to scroll: #{result['resized']}"
    assert_equal 0, result["resized"]["documentScroll"], "the document was left scrolled: #{result['resized']}"
    assert_equal false, result["resizedDesktopHeld"], "a shorter window with a mouse was taken for a keyboard: #{result}"
  end

  test "a page left alone is not laid out again every frame" do
    result = run_harness
    assert_equal 0, result["idleRefreshes"], "the reader refreshed with nothing changed: #{result}"
  end

  # The owner's game when "The command bar is still there on all the pages":
  # the preface, the opening scene, and a refused `> Look around`.
  test "a refused line is the newest turn, so the box is not on the turn before it" do
    result = run_harness
    refute result["dockOnOpeningBeforeRefusal"], "the box is offered on the opening, behind a refused line: #{result}"
    refute result["dockOnPrefaceBeforeRefusal"], "the box is offered on the preface, behind a refused line: #{result}"
    assert result["dockOnRefusal"], "no box on the refused line's page: #{result}"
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
        // THE IPHONE KEYBOARD, which headless Chrome has not got: a visual
        // viewport shorter than the layout one and panned down inside it, as
        // iOS reports it (`viewport_pin_controller_test.rb` does the same).
        const visual = { height: null, top: 0 }
        const viewport = new EventTarget()
        Object.defineProperties(viewport, {
          height: { get: () => visual.height ?? window.innerHeight },
          width: { get: () => window.innerWidth },
          offsetTop: { get: () => visual.top },
          scale: { get: () => 1 }
        })
        Object.defineProperty(window, "visualViewport", { configurable: true, get: () => viewport })
        // THE HOME-SCREEN APP'S KEYBOARD, which shrinks the layout viewport
        // too, after iOS has scrolled the document to show the field. iOS
        // keeps the layout viewport at the top of a document no taller than
        // it, so the visible area's `offsetTop` is the scroll. A scroll back
        // can be refused, as iOS might; and a touch screen can be a desktop.
        const windowHeight = Object.getOwnPropertyDescriptor(window, "innerHeight").get.bind(window)
        const ios = { inner: null, scroll: 0, refuse: false, fine: false }
        Object.defineProperty(window, "innerHeight", { configurable: true, get: () => ios.inner ?? windowHeight() })
        Object.defineProperty(window, "scrollY", { configurable: true, get: () => ios.scroll })
        window.scrollTo = (x, y) => {
          if (ios.refuse || y === ios.scroll) return
          ios.scroll = visual.top = y
          viewport.dispatchEvent(new Event("scroll"))
        }
        const media = window.matchMedia.bind(window)
        window.matchMedia = (query) => query.includes("pointer: fine") ? { matches: ios.fine } : media(query)
        const resized = (height, scroll) => {
          visual.height = height
          ios.inner = height
          ios.scroll = visual.top = scroll
          window.dispatchEvent(new Event("scroll"))
          window.dispatchEvent(new Event("resize"))
          viewport.dispatchEvent(new Event("resize"))
          viewport.dispatchEvent(new Event("scroll"))
        }
        const keyboard = (height, top) => {
          visual.height = height
          visual.top = top
          viewport.dispatchEvent(new Event("resize"))
          viewport.dispatchEvent(new Event("scroll"))
        }
        const settle = () => new Promise((r) => setTimeout(r, 50))
        const out = {}
        try {
          const reader = new Reader(document.getElementById("reader"))
          reader.connect()
          await settle()
          let refreshes = 0
          const refresh = reader.refresh.bind(reader)
          reader.refresh = () => { refreshes++; refresh() }
          await settle()
          await settle()
          out.idleRefreshes = refreshes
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

          // The keyboard comes up on the newest turn's first page, the box
          // focused; then the predictive bar makes it taller; then it goes.
          const book = () => ({ total: reader.total, page: reader.page, scrollLeft: flow().scrollLeft, flowHeight: flow().clientHeight })
          const rect = (selector) => document.querySelector(selector).getBoundingClientRect()
          out.keyboardBefore = book()
          box.focus({ preventScroll: true })
          keyboard(window.innerHeight - 178, 178)
          await settle()
          const pages = document.querySelector(".reader-pages")
          out.keyboardUp = {
            ...book(),
            visibleTop: 178, visibleHeight: window.innerHeight - 178,
            marker: document.querySelector(".reader-marker").textContent,
            shellTop: rect("main").top, shellHeight: rect("main").height,
            dockShown: docked(), dockTop: rect(".reader-dock").top, dockBottom: rect(".reader-dock").bottom,
            pagesTop: rect(".reader-pages").top, pagesBottom: rect(".reader-pages").bottom,
            documentScroll: document.scrollingElement.scrollTop,
            pagesScroll: pages.scrollHeight > pages.clientHeight && getComputedStyle(pages).overflowY === "auto"
          }
          keyboard(window.innerHeight - 222, 222)
          await settle()
          out.keyboardTaller = book()
          box.blur()
          keyboard(null, 0)
          await settle()
          out.keyboardDown = { ...book(), held: document.documentElement.classList.contains("paged-keyboard") }

          // The home-screen app: the same 178px keyboard, but the layout
          // viewport shrinks with the visible area, after iOS has scrolled
          // the document to show the box above where the keyboard comes.
          // Once with the scroll undone, and once with iOS refusing to undo
          // it. (On a screen with a mouse it is not a keyboard: at the end,
          // since there the book is laid out again.)
          const screen = (scroll) => ({
            ...book(),
            held: document.documentElement.classList.contains("paged-keyboard"),
            documentScroll: ios.scroll,
            shellTop: rect("main").top - scroll, shellHeight: rect("main").height,
            dockTop: rect(".reader-dock").top - scroll, dockBottom: rect(".reader-dock").bottom - scroll,
            pagesTop: rect(".reader-pages").top - scroll, pagesBottom: rect(".reader-pages").bottom - scroll
          })
          const shrink = (shape) => {
            Object.assign(ios, shape)
            box.focus({ preventScroll: true })
            const visible = window.innerHeight - 178
            const reveal = Math.round(box.getBoundingClientRect().bottom - visible)
            resized(visible, reveal)
            return { reveal, visibleHeight: visible }
          }
          const unshrink = async () => {
            box.blur()
            resized(null, 0)
            await settle()
            Object.assign(ios, { refuse: false, fine: false })
            return book()
          }
          out.resizedBefore = book()
          for (const [ name, shape ] of [ [ "resized", {} ], [ "resizedRefused", { refuse: true } ] ]) {
            const shrunk = shrink(shape)
            await settle()
            out[name] = { ...screen(ios.scroll), ...shrunk }
            out[name].down = await unshrink()
          }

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

          // The owner's game: the opening, then a line the engine refused,
          // which stands where its turn would have been.
          flow().querySelector(".place").insertAdjacentHTML("beforebegin",
            '<p class="command" data-reader-block="ending">&gt; Look around</p>' +
            '<div class="notice"><p>The game cannot read free-typed lines right now.</p></div>')
          await settle()
          reader.show(reader.starts[1])
          await settle()
          out.dockOnOpeningBeforeRefusal = docked()
          reader.show(0)
          await settle()
          out.dockOnPrefaceBeforeRefusal = docked()
          reader.newest()
          await settle()
          out.dockOnRefusal = docked()

          // A desktop window made as short with the box focused is a window,
          // not a keyboard: no hold.
          shrink({ fine: true })
          out.resizedDesktopHeld = document.documentElement.classList.contains("paged-keyboard")
          await unshrink()
        } catch (error) {
          out.error = String(error && error.stack || error)
        }
        document.body.dataset.result = JSON.stringify(out)
      </script>
    HTML
  end
end
