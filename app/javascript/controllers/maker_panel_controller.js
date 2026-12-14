import { Controller } from "@hotwired/stimulus"

// THE MAKER PANE'S OWN BEHAVIOUR (`playthroughs/_maker_panel`): slid in from
// the right by its toggle in the header (`playthroughs/_maker_toggle`), out
// again by its close control, a swipe right, or Escape; fitted to the visual
// viewport, so its box stays above the iPhone keyboard; the thread kept at its
// foot as lines arrive; each message sent with the screen it was sent from;
// and the box cleared only for a message the server took.
//
// The lines themselves arrive over the cable (`Playthrough::MakerLine#broadcast_drawn!`),
// so nothing here draws one.
//
// THE PAGE UNDERNEATH IS LEFT ALONE. The paged reader (`reader_controller.js`)
// listens on its own element, which the pane is outside, so a tap or a swipe
// here never turns a page; the one key it hears from the document, an arrow
// pressed in here, stops at the pane (`#hold`).
const SWIPE = 60
const OPEN = "data-open"
// A pane shorter than this -- the iPhone with its keyboard up -- is marked
// `data-short`, and the stylesheet gives the thread the switch's sentence.
const SHORT = 420

export default class extends Controller {
  static targets = [ "thread", "field", "rejected", "device", "replay" ]

  connect() {
    // Script is here, so the toggle opens the pane rather than `:target`.
    this.element.setAttribute("data-enhanced", "")
    this.fit = this.fit.bind(this)
    this.viewport = window.visualViewport
    this.viewport?.addEventListener("resize", this.fit)
    this.viewport?.addEventListener("scroll", this.fit)
    this.fit()

    this.observer = new MutationObserver((records) => this.arrived(records))
    if (this.hasThreadTarget) this.observer.observe(this.threadTarget, { childList: true, subtree: true })

    // A page loaded at `#maker_panel` -- the redirect after a message sent
    // without script, or a link -- opens with the pane open.
    if (location.hash === `#${this.element.id}`) this.open({ focus: false })
    else this.shut({ restore: false })
  }

  disconnect() {
    this.observer?.disconnect()
    this.viewport?.removeEventListener("resize", this.fit)
    this.viewport?.removeEventListener("scroll", this.fit)
  }

  get isOpen() {
    return this.element.hasAttribute(OPEN)
  }

  get toggles() {
    return document.querySelectorAll(`[data-maker-panel-toggle][aria-controls="${this.element.id}"]`)
  }

  // --- open and shut ------------------------------------------------------

  // THE BOX TAKES THE CURSOR ONLY WHERE THERE IS A KEYBOARD ALREADY. On a
  // phone a focused field raises the on-screen keyboard over half the thread,
  // and the pane is opened as often to read an answer as to write one.
  open({ focus = true } = {}) {
    this.element.setAttribute(OPEN, "")
    this.element.inert = false
    this.element.setAttribute("aria-hidden", "false")
    this.toggles.forEach((toggle) => {
      toggle.setAttribute("aria-expanded", "true")
      toggle.removeAttribute("data-unread")
    })
    this.fit()
    this.toFoot()
    if (!focus) return

    const target = this.hasFieldTarget && window.matchMedia?.("(hover: hover) and (pointer: fine)").matches
      ? this.fieldTarget
      : this.element
    target.focus({ preventScroll: true })
  }

  shut({ restore = true } = {}) {
    const hadFocus = this.element.contains(document.activeElement)
    this.element.removeAttribute(OPEN)
    this.element.inert = true
    this.element.setAttribute("aria-hidden", "true")
    this.toggles.forEach((toggle) => toggle.setAttribute("aria-expanded", "false"))
    if (hadFocus) document.activeElement.blur()
    if (restore && hadFocus) this.toggles[0]?.focus({ preventScroll: true })
  }

  toggle() {
    this.isOpen ? this.shut() : this.open()
  }

  // The toggle lives in the header and the close control in the pane; both
  // are links, so the click is taken here and the page's hash left alone.
  clicked(event) {
    if (event.defaultPrevented || event.button !== 0) return

    const toggle = event.target.closest?.("[data-maker-panel-toggle]")
    if (toggle?.getAttribute("aria-controls") === this.element.id) {
      event.preventDefault()
      this.toggle()
    } else if (event.target.closest?.("[data-maker-panel-close]") && this.element.contains(event.target)) {
      event.preventDefault()
      this.shut()
    }
  }

  key(event) {
    if (event.key !== "Escape" || !this.isOpen || event.defaultPrevented) return
    if (document.querySelector("dialog[open]")) return

    event.preventDefault()
    this.shut()
  }

  // An arrow, Page Up or Down, Home or End pressed in the pane moves the
  // thread or the cursor, never the pages underneath.
  hold(event) {
    if ([ "ArrowLeft", "ArrowRight", "PageUp", "PageDown", "Home", "End" ].includes(event.key)) event.stopPropagation()
  }

  // A SWIPE RIGHT SHUTS IT: mostly sideways, and far enough to mean it.
  touchstart(event) {
    const touch = event.touches[0]
    this.start = event.touches.length === 1 ? { x: touch.clientX, y: touch.clientY } : null
  }

  touchend(event) {
    const start = this.start
    this.start = null
    if (!start || !this.isOpen) return

    const touch = event.changedTouches[0]
    const dx = touch.clientX - start.x
    const dy = touch.clientY - start.y
    if (dx > SWIPE && Math.abs(dy) < dx / 2) this.shut()
  }

  // --- the shell -----------------------------------------------------------

  // The pane's top and height are the visual viewport's, the same reading the
  // paged reader takes for the page: never lower than the keyboard took it,
  // because pulled past the bottom iOS grows `offsetTop` by the pull as well
  // (`viewport_pin_controller.js` has the measurement). The keyboard is
  // measured as the reader measures it, in both of its shapes. Where the
  // layout viewport shrinks with the visible area (the home-screen app),
  // `innerHeight - height` is 0, which left the pane 301px above the screen
  // with only its box showing, at the top; so there it is measured against
  // the tallest height seen at this width, while the box has focus on a touch
  // screen (`reader_controller.js` has the owner's report).
  fit() {
    const height = this.viewport ? this.viewport.height : window.innerHeight
    const width = window.innerWidth
    if (this.tallest?.width !== width) this.tallest = { width, height: window.innerHeight }
    this.tallest.height = Math.max(this.tallest.height, window.innerHeight)
    const typing = this.hasFieldTarget && document.activeElement === this.fieldTarget &&
      !window.matchMedia?.("(hover: hover) and (pointer: fine)").matches
    const keyboard = Math.max(0, window.innerHeight - height, typing ? this.tallest.height - height : 0)
    const top = this.viewport ? Math.min(Math.max(0, this.viewport.offsetTop), keyboard) : 0
    this.element.style.setProperty("--pane-top", `${top}px`)
    this.element.style.setProperty("--pane-height", `${height}px`)
    this.element.toggleAttribute("data-short", height < SHORT)
    if (this.isOpen) this.toFoot()
  }

  // --- the thread ----------------------------------------------------------

  // NEWEST AT THE FOOT, AND THE FOOT IN VIEW: the thread scrolls inside its own
  // box, never the page.
  toFoot() {
    if (!this.hasThreadTarget) return

    this.threadTarget.scrollTop = this.threadTarget.scrollHeight
  }

  // A LINE DRAWN AGAIN WHERE IT STANDS is an answer, or the Maker's word on a
  // press: the toggle's dot says so while the pane is shut. A new line is the
  // owner's own and lights nothing.
  arrived(records) {
    this.toFoot()
    if (this.isOpen) return

    const removed = new Set(records.flatMap((record) => [ ...record.removedNodes ]).map((node) => node.id).filter(Boolean))
    const redrawn = records.some((record) => [ ...record.addedNodes ].some((node) => node.id && removed.has(node.id)))
    if (redrawn) this.toggles.forEach((toggle) => toggle.setAttribute("data-unread", ""))
  }

  // --- sending -------------------------------------------------------------

  // THE SCREEN IT WAS SENT FROM, filled in as the form goes, from pocket-kit's
  // browser core: `describeDevice()` and `replayEvents()` are the two calls its
  // own feedback controller makes, so a message here carries exactly what the
  // feedback button's note did, and the server checks it with pocket-kit's
  // rules (`Playthrough::MakerLine::Context`). Runs on the form's `submit`,
  // before Turbo reads the form. Without pocket-kit's core the fields go empty
  // and the line is sent without them.
  //
  // A BLANK BOX IS NOT SENT. On the iPhone one tap on Send has arrived as two
  // submits in the same second, the second after the answer to the first had
  // cleared the box; the server takes nothing from a blank one, so it is
  // stopped here, before Turbo reads the form, and the pane is left as it is
  // (`MakerLinesController#create` has the rest of that report).
  describe(event) {
    if (event.target !== this.element.querySelector("form.maker-say")) return
    if (this.hasFieldTarget && !this.fieldTarget.value.trim()) {
      event.preventDefault()
      return
    }

    const pocketKit = window.PocketKit
    const values = pocketKit?.describeDevice?.() ?? {}
    this.deviceTargets.forEach((input) => { input.value = values[input.dataset.field] ?? "" })
    if (this.hasReplayTarget) this.replayTarget.value = pocketKit?.replayEvents?.() ?? ""
  }

  // A MESSAGE TAKEN CLEARS THE BOX; ONE REFUSED SAYS SO. The line comes off the
  // payload Turbo sent, not the field, and the box is cleared only while it
  // still holds exactly that, so words typed while the POST was in flight are
  // left alone -- the same three guards the play box keeps (`play_controller.js`).
  // Only the pane's own message form: the switch and the answer buttons are
  // records, not typing. The replay goes from the page either way; the next
  // message takes a fresh one.
  acknowledge(event) {
    const form = event.target
    if (!form.matches?.(".maker-say")) return

    if (this.hasReplayTarget) this.replayTarget.value = ""
    if (!event.detail?.success) {
      if (this.hasRejectedTarget) this.rejectedTarget.hidden = false
      return
    }
    if (this.hasRejectedTarget) this.rejectedTarget.hidden = true

    const line = event.detail.formSubmission?.body?.get?.("line")
    if (this.hasFieldTarget && line && this.fieldTarget.value === line) this.fieldTarget.value = ""
  }
}
