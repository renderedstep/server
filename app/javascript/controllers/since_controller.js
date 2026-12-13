import { Controller } from "@hotwired/stimulus"

// HOW LONG A LINE TO THE MAKER HAS BEEN WAITING, kept ticking.
//
// On the `<time>` under "The Maker is reading this." (`playthroughs/_maker_waiting`).
// The server renders the words once (`Playthrough::MakerLine.since`); this says
// the same thing the same way as the minutes pass, so a page left open does not
// claim "just now" for ever. The answer replaces the whole line, taking this
// element and its timer with it.
export default class extends Controller {
  connect() {
    this.tick = this.tick.bind(this)
    this.tick()
    this.timer = setInterval(this.tick, 15000)
  }

  disconnect() {
    clearInterval(this.timer)
  }

  tick() {
    const sent = Date.parse(this.element.getAttribute("datetime"))
    if (Number.isNaN(sent)) return

    const minutes = Math.floor((Date.now() - sent) / 60000)
    let words
    if (minutes < 1) words = "just now"
    else if (minutes < 60) words = `${minutes} min ago`
    else words = `${Math.floor(minutes / 60)} h ${minutes % 60} min ago`
    if (this.element.textContent !== words) this.element.textContent = words
  }
}
