import { Controller } from "@hotwired/stimulus"

// THE PLAY PAGE AS A BOOK: one block at a time, paged forward and back,
// instead of a log scrolled up and down. The owner's call, from an iPhone:
// "like an ebook where I'm receiving one block of text at a time and then
// paging forward".
//
// A BLOCK is what one line produced -- the `>` line at its top and what
// answered it: a turn in the log (`.entry`), a `//` line to the Maker, or one
// of the pieces `playthroughs/_turn_log` marks `data-reader-block` (the
// preface, the turn in flight, a refusal or failure where the turn would have
// been). Each starts a page of its own, and a block too long for the screen
// runs on to the next page, broken between paragraphs.
//
// THE BROWSER LAYS THE PAGES OUT, NOT THIS FILE. `.reader-flow` is a
// multi-column box one column wide with a fixed height, so whatever does not
// fit runs into further columns to the right, and a page is one column. A
// block starts a column (`break-before: column`) and a paragraph is not split
// across two unless it is longer than a page (`break-inside: avoid`); the
// layout's `html.paged` rules say both. This keeps every element where Turbo
// expects it: narration still streams into `#stream`, a Maker line is still
// replaced by its id, a form is still the form it was, and nothing is cloned.
// What is here is only where the reader is, and how they move.
//
// TURNING A PAGE IS `scrollLeft` on the flow, a whole column at a time. Not a
// transform: a focused control (a keyboard user tabbing through the log) and
// the browser's own find scroll the flow to reveal what they found, and
// `focusin` / `scroll` take the reader to that page rather than leaving it
// half way between two.
//
// THE PAGE FITS THE VISUAL VIEWPORT. On iOS the keyboard shrinks the visual
// viewport and not the layout one, so the shell (`main`) is pinned to the
// visual viewport's top and height through two custom properties, with the
// same overscroll clamp `viewport_pin_controller.js` uses; when that changes
// size -- a rotation, a pinch -- the flow is a new size, the browser reflows
// the columns, and the reader keeps its place by the first paragraph on the
// page it was on.
//
// THE KEYBOARD DOES NOT REPAGINATE THE BOOK. The owner, typing on an iPhone:
// "the paging shows an extra page that isn't there if I stop typing". A page
// laid out to the 346px left above the keyboard is barely half the page it
// was, so every block ran on to pages that did not exist a moment before --
// three pages became five and the reader moved from 3 / 3 to 4 / 5 under the
// player's thumb. So while the keyboard is up the flow keeps the height it had
// without it (`--reader-page`, held from the last height seen before the
// keyboard came) and the pages box scrolls up and down instead: the page is
// the same page, its top is what shows, the rest is a drag away, and the
// count does not move. When the keyboard goes the hold is let go, and since
// nothing was laid out again the reader is on the page it was on.
//
// THE KEYBOARD COMES IN TWO SHAPES, and the shell has to know it in both. In
// Safari in a tab the layout viewport keeps its height and only the visual
// one shrinks and pans down, so the keyboard is `innerHeight` less the
// visible height. In the home-screen app (the owner's iPhone, iOS 18.7, on
// 2026-12-13) the layout viewport shrinks with it -- both 375x346 -- so that
// difference is 0, yet iOS has already scrolled the document 301px, to show
// the field where it stood on the 667px screen. Measured against `innerHeight`
// the keyboard was nothing: the hold never came, so the book was laid out
// again to 346px, and the shell stayed at the layout top, 301px above the
// screen, its last 45px -- the box -- "at the top of the screen" with nothing
// under it. So the keyboard is measured against the tallest height seen at
// this width as well, counted only while a field has focus on a touch screen,
// since a desktop window made shorter is not a keyboard.
//
// AND THE DOCUMENT DOES NOT SCROLL. The shell is fixed and the document has
// nothing of its own to show, so whatever scrolled it (iOS revealing a field,
// in either shape) is undone, and the visible area and the shell meet at the
// top. Should iOS not let it go, the shell still follows the visible area down.
//
// THE DOCK IS FOR THE NEWEST TURN ONLY. "The command bar should only be there
// on the latest turn. You can't take actions on previous turns" -- the
// owner's call. On a page before the newest turn's block the shell is marked
// `reader-past` and the layout hides the dock (the box, the receipt, a saved
// turn's button); the pages take its height, so the resize lays them out
// again and the reader keeps its paragraph. The newest turn is the last
// `.entry`, the turn in flight, or what stands where a turn would have been
// (`data-reader-block=ending`: a refused line, a failed turn, the safety
// notice) -- each is a `>` line the player typed, and the owner, whose newest
// line had been refused, found the box "still there on all the pages" when a
// refusal was read with the turn before it. A `//` line after the newest turn
// is read with it, and on a game with nothing but its opening the preface
// counts too, since the player has taken no turn to be behind.
//
// WITHOUT SCRIPT NONE OF THIS RUNS: `html.paged` is set here, so the page is
// the scrolling log, the box under it, and nothing to page.
//
// Elements are found by class rather than as Stimulus targets, so
// `test/javascript/reader_controller_test.rb` can drive this file in a real
// browser with nothing but a stand-in `Controller`.
const BLOCK = ".log > .entry, .log > .maker-line, [data-reader-block]"
// A block that answers a typed line, as against a `//` line or the preface.
const TURN = ".log > .entry, [data-reader-block=pending], [data-reader-block=ending]"
const ANCHOR = ".para, p, li, blockquote, h2, h3, form, .sheet-line, .sheet, .notice, .entry"
// Prose a model wrote as one run of text, paragraphs apart by a blank line.
const SPLIT = ".preface, .turn, .line"
const INTERACTIVE = "a, button, input, textarea, select, summary, label, [contenteditable]"
// A tap on the left part of the text goes back, anywhere else forward.
const BACK_ZONE = 0.4
// px: a swipe is at least this far sideways; a tap moves less than TAP.
const SWIPE = 40
const TAP = 10
// px of visible height under which the header folds to one line: an iPhone
// with its keyboard up, not one without it.
const SHORT = 480
// A screen with a mouse or trackpad has a keyboard of its own, not one that
// comes up over the page (`maker_panel_controller.js` asks the same).
const FINE = "(hover: hover) and (pointer: fine)"

export default class extends Controller {
  connect() {
    this.root = document.documentElement
    this.flow = null
    this.page = 0
    this.total = 1
    this.stride = 1
    this.target = 0
    this.blocks = []
    this.keys = []
    this.starts = []
    this.current = 0
    this.anchors = []
    this.position = null
    this.jump = false
    this.held = null
    this.tallest = null

    for (const name of [ "fit", "changed", "key", "click", "touchstart", "touchend", "focused", "scrolled" ]) {
      this[name] = this[name].bind(this)
    }

    this.root.classList.add("paged")
    this.bar = this.element.querySelector(".reader-bar")
    if (this.bar) this.bar.hidden = false

    this.viewport = window.visualViewport
    this.viewport?.addEventListener("resize", this.fit)
    this.viewport?.addEventListener("scroll", this.fit)
    window.addEventListener("resize", this.fit)
    window.addEventListener("scroll", this.fit)
    document.addEventListener("keydown", this.key)
    this.element.addEventListener("click", this.click)
    this.element.addEventListener("touchstart", this.touchstart, { passive: true })
    this.element.addEventListener("touchend", this.touchend, { passive: false })
    this.element.addEventListener("focusin", this.focused)

    // Everything that can move a page boundary: a turn landing, a batch of
    // prose, a Maker line drawn or answered, a fold opened, the receipt shown.
    this.observer = new MutationObserver(this.changed)
    this.observer.observe(this.element, {
      childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: [ "open", "hidden" ]
    })
    this.resizer = new ResizeObserver(this.changed)

    this.fit()
    this.refresh()
  }

  disconnect() {
    cancelAnimationFrame(this.frame)
    this.frame = null
    this.observer.disconnect()
    this.resizer.disconnect()
    this.viewport?.removeEventListener("resize", this.fit)
    this.viewport?.removeEventListener("scroll", this.fit)
    window.removeEventListener("resize", this.fit)
    window.removeEventListener("scroll", this.fit)
    document.removeEventListener("keydown", this.key)
    this.element.removeEventListener("click", this.click)
    this.element.removeEventListener("touchstart", this.touchstart)
    this.element.removeEventListener("touchend", this.touchend)
    this.element.removeEventListener("focusin", this.focused)
    this.flow?.removeEventListener("scroll", this.scrolled)
    this.root.classList.remove("paged", "paged-short", "paged-keyboard")
    this.element.classList.remove("reader-past")
    this.root.style.removeProperty("--reader-top")
    this.root.style.removeProperty("--reader-height")
    this.root.style.removeProperty("--reader-page")
    if (this.bar) this.bar.hidden = true
  }

  // --- moving ------------------------------------------------------------

  back() { this.turn(-1) }

  forward() { this.turn(1) }

  // THE NEWEST BLOCK, from its first page -- where a turn opens.
  newest() {
    this.jump = false
    this.show(this.starts.at(-1) ?? 0)
  }

  turn(step) {
    this.jump = false
    this.show(this.page + step)
  }

  // SENDING A LINE JUMPS TO THE BLOCK IT MAKES, whenever that arrives: the
  // turn is queued, then it streams, and the block is drawn only then. Armed
  // as the line goes and disarmed if the server did not take it. A Maker
  // press or a paragraph posts no `command`, and moves nothing.
  submitting(event) {
    if (event.detail?.formSubmission?.body?.get?.("command")) this.jump = true
  }

  submitted(event) {
    if (!event.detail?.success && event.detail?.formSubmission?.body?.get?.("command")) this.jump = false
  }

  // ARROWS AND PAGE UP / PAGE DOWN TURN THE PAGE, but never while the player
  // is typing: in the box they move the caret, and that is not ours to take.
  // Home and End go to the first page and the newest block.
  key(event) {
    if (event.defaultPrevented || event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return
    if (this.typing(event.target) || this.typing(document.activeElement)) return
    if (document.querySelector("dialog[open]")) return

    const step = { ArrowRight: 1, PageDown: 1, ArrowLeft: -1, PageUp: -1 }[event.key]
    if (step) {
      event.preventDefault()
      this.turn(step)
    } else if (event.key === "Home") {
      event.preventDefault()
      this.turn(-this.page)
    } else if (event.key === "End") {
      event.preventDefault()
      this.newest()
    }
  }

  typing(element) {
    if (!element?.matches) return false
    if (element.isContentEditable || element.matches("textarea, select")) return true
    return element.matches("input") && ![ "submit", "button", "reset", "checkbox", "image", "hidden" ].includes(element.type)
  }

  // A CLICK OR TAP ON THE TEXT TURNS THE PAGE: the left part back, the rest
  // forward. Never on a control, and never when it ended a text selection.
  click(event) {
    if (event.defaultPrevented || event.button !== 0 || !this.flow?.contains(event.target)) return
    if (event.target.closest(INTERACTIVE) || !this.nothingSelected()) return

    this.tapAt(event.clientX)
  }

  // A SWIPE TURNS IT TOO, left for forward. A tap is answered here rather
  // than by the click that follows it, and the click is cancelled, so a tap
  // on the text does not take focus out of the box and drop the keyboard.
  touchstart(event) {
    const touch = event.touches.length === 1 ? event.touches[0] : null
    this.touch = touch && this.flow?.contains(event.target)
      ? { x: touch.clientX, y: touch.clientY, at: event.timeStamp, target: event.target }
      : null
  }

  touchend(event) {
    const start = this.touch
    this.touch = null
    const touch = event.changedTouches[0]
    if (!start || !touch || event.touches.length) return

    const dx = touch.clientX - start.x
    const dy = touch.clientY - start.y
    if (Math.abs(dx) >= SWIPE && Math.abs(dx) > 1.5 * Math.abs(dy)) {
      event.preventDefault()
      this.turn(dx < 0 ? 1 : -1)
    } else if (Math.abs(dx) < TAP && Math.abs(dy) < TAP && event.timeStamp - start.at < 500 &&
               !start.target.closest(INTERACTIVE) && this.nothingSelected()) {
      event.preventDefault()
      this.tapAt(touch.clientX)
    }
  }

  tapAt(x) {
    const rect = this.flow.getBoundingClientRect()
    this.turn(x - rect.left < rect.width * BACK_ZONE ? -1 : 1)
  }

  nothingSelected() {
    const selection = window.getSelection?.()
    return !selection || selection.isCollapsed
  }

  // A control focused on another page -- Tab through the log -- takes the
  // reader there; the browser has already scrolled the flow to show it.
  focused(event) {
    if (!this.flow?.contains(event.target)) return

    const page = this.pageOf(event.target)
    if (page !== null && page !== this.page) this.show(page)
  }

  // Anything else that scrolled the flow (the browser's find) is squared up
  // to the page it landed on.
  scrolled() {
    if (Math.abs(this.flow.scrollLeft - this.target) <= 1) return

    this.show(Math.round(this.flow.scrollLeft / this.stride))
  }

  // --- the shell ---------------------------------------------------------

  // The shell's top and height are the visual viewport's, with the document
  // first put back at its top. Never lower than the keyboard took it: pulled
  // past the bottom, iOS grows `offsetTop` by the pull as well
  // (`viewport_pin_controller.js` has the measurement).
  fit() {
    if (window.scrollY > 0) window.scrollTo(window.scrollX, 0)
    const height = this.viewport ? this.viewport.height : window.innerHeight
    const keyboard = this.keyboard(height)
    const top = this.viewport ? Math.min(Math.max(0, this.viewport.offsetTop), keyboard) : 0
    this.hold(keyboard > 0 && (this.viewport?.scale ?? 1) === 1)
    this.root.style.setProperty("--reader-top", `${top}px`)
    this.root.style.setProperty("--reader-height", `${height}px`)
    this.root.classList.toggle("paged-short", height < SHORT)
  }

  // How much of the screen the keyboard has, in either shape: what the
  // layout viewport has over the visible area, or -- where the layout
  // viewport shrank with it -- what the tallest height seen at this width
  // has, while a field is focused on a touch screen.
  keyboard(height) {
    const width = window.innerWidth
    if (this.tallest?.width !== width) this.tallest = { width, height: window.innerHeight }
    this.tallest.height = Math.max(this.tallest.height, window.innerHeight)

    const touch = !window.matchMedia?.(FINE).matches
    const resized = touch && this.typing(document.activeElement) ? this.tallest.height - height : 0
    return Math.max(0, window.innerHeight - height, resized)
  }

  // The flow's height from before the keyboard came, read before the shell
  // shrinks to the visible area, and kept until the keyboard goes. A pinch
  // shrinks the visual viewport as well, and is not a keyboard. A rotation
  // with the keyboard up lets go -- the height held was the other way up --
  // and the pages follow the visible area until the keyboard has gone.
  hold(keyboard) {
    const width = window.innerWidth
    if (this.held && (!keyboard || this.held.width !== width)) {
      this.root.classList.remove("paged-keyboard")
      this.root.style.removeProperty("--reader-page")
      this.held = keyboard ? { width, rotated: true } : null
    }
    if (!keyboard || this.held || !this.flow?.clientHeight) return

    this.held = { width }
    this.root.style.setProperty("--reader-page", `${this.flow.clientHeight}px`)
    this.root.classList.add("paged-keyboard")
  }

  changed() {
    if (this.frame) return

    this.frame = requestAnimationFrame(() => {
      this.frame = null
      this.refresh()
    })
  }

  // --- where the reader is -----------------------------------------------

  // WHERE TO BE AFTER THE PAGE CHANGED UNDER THE READER. In this order:
  //
  //   * the first time, the newest block -- or the preface, on a game that
  //     has nothing yet but its opening;
  //   * the finished turn replacing the one in flight is the same block, so
  //     a reader who paged on while it streamed stays on that page of it;
  //   * a block that was not there before opens on its first page, if the
  //     reader just sent a line or was already reading the newest block;
  //   * otherwise the reader stays put: with a field they are typing in on
  //     the page (writing mode's edit box, as the keyboard comes up), on the
  //     paragraph they were reading, or failing that the same page of the
  //     same block.
  refresh() {
    const before = this.position
    if (!this.layout()) return

    let page
    const fresh = before ? this.keys.findIndex((key) => !before.keys.has(key)) : -1
    if (!before) {
      page = this.blocks.length > 2 ? this.starts.at(-1) : 0
    } else if (fresh >= 0 && before.key === "pending" && !this.keys.includes("pending")) {
      page = this.within(fresh, before.offset)
    } else if (fresh >= 0 && (this.jump || before.newest)) {
      page = this.starts[fresh]
      this.jump = false
    } else if (this.flow.contains(document.activeElement) && this.typing(document.activeElement)) {
      page = this.pageOf(document.activeElement) ?? this.page
    } else if (before.anchor?.isConnected && this.flow.contains(before.anchor)) {
      page = this.pageOf(before.anchor) ?? this.page
    } else {
      const index = this.keys.indexOf(before.key)
      page = index >= 0 ? this.within(index, before.offset) : this.page
    }
    this.show(page)
  }

  layout() {
    const flow = this.element.querySelector(".reader-flow")
    if (!flow) return false

    if (flow !== this.flow) {
      if (this.flow) {
        this.flow.removeEventListener("scroll", this.scrolled)
        this.resizer.unobserve(this.flow)
      }
      this.flow = flow
      flow.addEventListener("scroll", this.scrolled)
      this.resizer.observe(flow)
    }
    this.split()

    const width = flow.clientWidth
    if (!width) return false

    // A column exactly as wide as the flow, in px. Not `column-count: 1`
    // alone: WebKit does not make a multi-column box of that, and Safari is
    // the browser this is for.
    if (flow.style.columnWidth !== `${width}px`) flow.style.columnWidth = `${width}px`
    const gap = parseFloat(getComputedStyle(flow).columnGap) || 0
    this.stride = width + gap
    this.total = Math.max(1, Math.round((flow.scrollWidth + gap) / this.stride))

    this.blocks = [ ...flow.querySelectorAll(BLOCK) ].filter((block) => block.getClientRects().length)
    this.keys = this.blocks.map((block) => block.dataset.readerKey || block.dataset.readerBlock || block.id)
    this.starts = this.blocks.map((block) => this.pageOf(block))
    if (!this.blocks.length) {
      this.keys = [ "" ]
      this.starts = [ 0 ]
    }
    // The first block the dock is shown on: the newest turn's.
    const turn = this.blocks.findLastIndex((block) => block.matches(TURN))
    const opening = this.blocks.slice(0, turn).every((block) => block.dataset.readerBlock === "preface")
    this.current = turn < 0 || opening ? 0 : turn
    this.anchors = [ ...flow.querySelectorAll(ANCHOR) ]
      .map((element) => [ element, this.pageOf(element) ])
      .filter(([ , page ]) => page !== null)

    // What `split` changed is ours, not the page's: no second pass for it.
    this.observer.takeRecords()
    return true
  }

  show(page) {
    const from = this.page
    this.page = Math.min(this.total - 1, Math.max(0, page))
    // A page turned with the keyboard up opens at its top.
    if (this.page !== from && this.flow?.parentElement) this.flow.parentElement.scrollTop = 0
    const index = this.blockAt(this.page)
    this.position = {
      key: this.keys[index],
      offset: this.page - this.starts[index],
      anchor: this.anchorAt(this.page),
      newest: index === this.keys.length - 1,
      keys: new Set(this.keys)
    }

    this.target = this.page * this.stride
    if (this.flow && Math.abs(this.flow.scrollLeft - this.target) > 1) this.flow.scrollLeft = this.target
    this.mark(index)
  }

  // The dock only from the newest turn on; the marker, the ends of the book,
  // and "newest" only away from it. A box that had focus as its page went
  // is let go, so the arrow keys turn pages rather than talking to nothing.
  //
  // Only what changed is written. The bar is inside the observed element, and
  // writing the marker's text -- or `hidden` -- even unchanged is a mutation,
  // which laid the book out again on the next frame, which wrote the marker
  // again: every frame, for as long as the page was open (sixty a second in
  // the owner's replay, through every keystroke).
  mark(index) {
    const past = index < this.current
    this.element.classList.toggle("reader-past", past)
    if (past && document.activeElement?.closest?.(".reader-dock")) document.activeElement.blur()

    if (!this.bar) return

    const marker = this.bar.querySelector(".reader-marker")
    const label = `${this.page + 1} / ${this.total}`
    if (marker && marker.textContent !== label) marker.textContent = label
    const back = this.bar.querySelector(".reader-back")
    if (back) back.disabled = this.page === 0
    const forward = this.bar.querySelector(".reader-forward")
    if (forward) forward.disabled = this.page >= this.total - 1
    const newest = this.bar.querySelector(".reader-newest")
    const away = index < this.keys.length - 1
    if (newest && newest.hidden === away) newest.hidden = !away
  }

  // The column an element starts in. `getClientRects()[0]` is its first
  // fragment, so a block that runs over two pages starts on the first.
  pageOf(element) {
    const rect = element.getClientRects()[0]
    if (!rect || !this.flow) return null

    const x = rect.left - this.flow.getBoundingClientRect().left + this.flow.scrollLeft
    return Math.min(this.total - 1, Math.max(0, Math.floor((x + 2) / this.stride)))
  }

  blockAt(page) {
    let index = 0
    this.starts.forEach((start, i) => { if (start <= page) index = i })
    return index
  }

  // Page `offset` of block `index`, or its last page if it has fewer now.
  within(index, offset) {
    const start = this.starts[index]
    const end = index + 1 < this.starts.length ? this.starts[index + 1] - 1 : this.total - 1
    return start + Math.min(offset, Math.max(0, end - start))
  }

  // The first element that starts on `page`, which is what the reader was
  // reading if the page moves under them.
  anchorAt(page) {
    let low = 0
    let high = this.anchors.length
    while (low < high) {
      const middle = (low + high) >> 1
      if (this.anchors[middle][1] < page) low = middle + 1
      else high = middle
    }
    const found = this.anchors[low]
    return found && found[1] === page ? found[0] : null
  }

  // PARAGRAPHS A PAGE MAY BREAK BETWEEN. A model's prose is one run of text
  // with a blank line between paragraphs, drawn `white-space: pre-wrap`, so
  // there is nothing for `break-inside` to hold together. Each paragraph
  // becomes a `.para`, and each blank line between them a `.para-gap`, which
  // keeps the text -- every character of it, so `textContent` reads as it
  // did -- and lets the stylesheet set the gap as a margin that a page break
  // swallows. Streamed prose arrives as more text after the last span, so an
  // element is split again whenever it has loose text, and only an element of
  // nothing but text and these spans is touched.
  split() {
    for (const element of this.flow.querySelectorAll(SPLIT)) {
      let loose = false
      let foreign = false
      for (const node of element.childNodes) {
        if (node.nodeType === Node.TEXT_NODE) loose = true
        else if (!node.classList?.contains("para") && !node.classList?.contains("para-gap")) foreign = true
      }
      if (!loose || foreign) continue

      const fragment = document.createDocumentFragment()
      element.textContent.split(/(\n[ \t]*\n\s*)/).forEach((part, i) => {
        if (!part) return
        const span = document.createElement("span")
        span.className = i % 2 || !part.trim() ? "para-gap" : "para"
        span.textContent = part
        fragment.append(span)
      })
      element.replaceChildren(fragment)
    }
  }
}
