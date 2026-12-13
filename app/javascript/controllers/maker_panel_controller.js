import { Controller } from "@hotwired/stimulus"

// THE CHAT PANEL'S OWN BEHAVIOUR (`playthroughs/_maker_panel`): open where
// there is room for it, the thread kept at its foot as lines arrive, and the
// box cleared only for a message the server took.
//
// The lines themselves arrive over the cable (`Playthrough::MakerLine#broadcast_drawn!`),
// so nothing here draws one.
export default class extends Controller {
  static targets = [ "thread", "field", "rejected" ]

  // OPEN ON A WIDE SCREEN, FOLDED ON A NARROW ONE. On a wide screen the panel
  // has the right-hand gutter to itself. On a narrow one it stacks under the
  // log, and the play controller follows narration to the foot of the page, so
  // an open panel there would put the thread where the turn should be. The
  // same width as the stylesheet's breakpoint. The owner's own open or fold
  // after this is left alone.
  connect() {
    if (window.matchMedia?.("(min-width: 88rem)").matches) this.element.open = true

    this.observer = new MutationObserver(() => this.toFoot())
    if (this.hasThreadTarget) this.observer.observe(this.threadTarget, { childList: true, subtree: true })
    this.toFoot()
  }

  disconnect() {
    this.observer?.disconnect()
  }

  // NEWEST AT THE FOOT, AND THE FOOT IN VIEW: the thread scrolls inside its own
  // box, never the page.
  toFoot() {
    if (!this.hasThreadTarget) return

    this.threadTarget.scrollTop = this.threadTarget.scrollHeight
  }

  // A MESSAGE TAKEN CLEARS THE BOX; ONE REFUSED SAYS SO. The line comes off the
  // payload Turbo sent, not the field, and the box is cleared only while it
  // still holds exactly that, so words typed while the POST was in flight are
  // left alone -- the same three guards the play box keeps (`play_controller.js`).
  // Only the panel's own message form: the switch and the answer buttons are
  // records, not typing.
  acknowledge(event) {
    const form = event.target
    if (!form.matches?.(".maker-say")) return

    if (!event.detail?.success) {
      if (this.hasRejectedTarget) this.rejectedTarget.hidden = false
      return
    }
    if (this.hasRejectedTarget) this.rejectedTarget.hidden = true

    const line = event.detail.formSubmission?.body?.get?.("line")
    if (this.hasFieldTarget && line && this.fieldTarget.value === line) this.fieldTarget.value = ""
  }
}
