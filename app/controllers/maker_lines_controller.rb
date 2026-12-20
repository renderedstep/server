# THE PLAY PAGE'S MAKER PANE AND THE PRESSES ON THE MAKER'S ANSWERS. Nothing
# here plays a turn or asks a model anything: every action keeps a
# `Playthrough::MakerLine` row through the driver (`Playthrough::Session`) or
# the row itself, posts it to the letterbox, and draws it.
#
# DRAWN BY THE CABLE, AS A `//` LINE TYPED IN PLAY IS (`TurnsController#create`).
# A new line is appended to the panel's thread -- never to the story's log --
# by its own broadcast, so every page open on the game hears it the same way;
# the answer to the request itself carries only what the sending page alone
# needs. That way a reply the Maker writes a minute later, from another
# process, arrives exactly as the line did.
class MakerLinesController < ApplicationController
  # Where a press without script lands: the page opens with the pane open on
  # it (`maker_panel_controller.js`), which is where the line is drawn.
  PANEL = "maker_panel".freeze

  before_action :set_playthrough

  # A MESSAGE FROM THE CHAT PANE: a chat line, or a direction when it begins
  # with `//`. The answer spends the page's submission tokens, as a turn's does
  # (`turns/create.turbo_stream`), and names the line in the same header, so
  # the pane clears its box only for the line that was taken. It carries what
  # the owner's screen said as it was sent (`Playthrough::MakerLine::Context`).
  # Where the page draws no pane -- a game somebody was invited to, or a copy
  # with no letterbox (`Playthrough::MakerLine.paned?`) -- nothing is taken here.
  #
  # A BLANK MESSAGE TAKES NOTHING AND MOVES NOTHING: it is answered like a
  # taken one, minus the line, never with a redirect. Turbo follows a redirect
  # as a visit to the page, and `fetch` drops the `#maker_panel` fragment on
  # the way, so the page came back with the pane shut -- the owner's "Why does
  # the maker sidebar close when I submit text here?" on 2026-12-14 was this:
  # iOS delivered a second Send in the same second as the first, after the
  # answer had cleared the box, and the server log has the 200 and then the
  # 302. The pane also refuses a blank box itself
  # (`maker_panel_controller.js#describe`); this is the answer for a request
  # that gets here anyway. Without script it is still the redirect, which the
  # pane opens on (`:target`).
  def create
    return head(:not_found) unless Playthrough::MakerLine.paned?(@playthrough)

    context = Playthrough::MakerLine::Context.from(params, viewer: ->(id) { pocket_kit.replay_path(id) })
    maker_line = Playthrough::Session.new(@playthrough).talk_to_maker!(params[:line], params[:request_token],
                                                                       context: context)
    return respond_with_fresh_tokens if maker_line.nil?

    maker_line.broadcast_drawn! if maker_line.previously_new_record?
    response.headers[TurnsController::MAKER_LINE_HEADER] = maker_line.id.to_s
    respond_with_fresh_tokens
  rescue ActiveRecord::RecordInvalid
    head :conflict
  end

  # THE SIT-DOWN SWITCH. The form names the move it offers, so a resend cannot
  # flip it twice; a move it is already in writes nothing and only redraws it.
  def seat
    return head(:not_found) unless Playthrough::MakerLine.paned?(@playthrough)

    maker_line = Playthrough::Session.new(@playthrough).switch_seat!(params[:move], params[:request_token])
    maker_line.broadcast_drawn! if maker_line&.previously_new_record?
    respond_with_fresh_tokens(seat: true)
  rescue ActiveRecord::RecordInvalid
    head :conflict
  end

  # A PRESS ON THE MAKER'S ANSWER: the owner's choice out of the buttons the
  # answer's kind offers (`Playthrough::MakerLine::BUTTONS`), kept on the line
  # as a record and posted to the letterbox, never typed prose for anything to
  # parse. The row refuses a press its kind does not offer, a second press and
  # a press on a line nobody has answered; this only says so.
  #
  # The line is redrawn where it stands, in the log and the panel, for every
  # page open on the game over the cable and for this one in the answer. A
  # "Make it so" also submits the proposal as a direction, which is drawn the
  # way any new line is.
  #
  # A PRESS THAT WENT BACK ("From here", "From the door") has put the game back
  # at a checkpoint (`Playthrough::Session#press!`), so the whole log is
  # another one now: the page is sent to itself afresh rather than redrawn in
  # pieces, and every other page open on the game is sent it over the cable
  # (`NarrationJob.redraw`). A restore refused -- a turn still being told -- keeps no press, and
  # the line is redrawn here with why.
  def press
    maker_line = Playthrough::Session.new(@playthrough).press!(params[:id], params[:press])
    maker_line.broadcast_redrawn!
    maker_line.made&.broadcast_drawn!
    if Playthrough::MakerLine::GOING_BACK.key?(maker_line.press)
      NarrationJob.redraw(@playthrough.reload)
      return redirect_to(playthrough_path(@playthrough), status: :see_other)
    end

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: maker_line.places.map { |place|
          turbo_stream.replace(maker_line.dom_id_in(place), partial: "playthroughs/maker_line",
                                                            locals: { maker_line: maker_line, place: place })
        }
      end
      format.html { redirect_to playthrough_path(@playthrough, anchor: PANEL), status: :see_other }
    end
  rescue Playthrough::MakerLine::Refused
    head :conflict
  rescue Playthrough::Checkpoint::Restore::Refused => e
    maker_line = @playthrough.maker_lines.find(params[:id])
    # The place the press came from first: its reason is the one focused.
    places = maker_line.places.sort_by { |place| place.to_s == params[:place] ? 0 : 1 }
    respond_to do |format|
      format.turbo_stream do
        render status: :conflict, turbo_stream: places.map { |place|
          turbo_stream.replace(maker_line.dom_id_in(place), partial: "playthroughs/maker_line",
                                                            locals: { maker_line: maker_line, place: place, refusal: e.message })
        }
      end
      format.html { redirect_to playthrough_path(@playthrough, anchor: PANEL), status: :see_other }
    end
  end

  private

  def set_playthrough
    @playthrough = Playthrough.find(params[:playthrough_id])
  end

  def respond_with_fresh_tokens(seat: false)
    @request_token = SecureRandom.uuid
    respond_to do |format|
      format.turbo_stream do
        streams = [ turbo_stream.replace_all(".request-token", partial: "turns/request_token",
                                                                locals: { token: @request_token }) ]
        if seat
          streams << turbo_stream.replace(Playthrough::MakerLine::SEAT, partial: "playthroughs/maker_seat",
                                                                        locals: { playthrough: @playthrough })
        end
        render turbo_stream: streams
      end
      format.html { redirect_to playthrough_path(@playthrough, anchor: "maker_panel"), status: :see_other }
    end
  end
end
