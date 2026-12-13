# THE PLAY PAGE'S MAKER PANE AND THE PRESSES ON THE MAKER'S ANSWERS. Nothing
# here plays a turn or asks a model anything: every action keeps a
# `Playthrough::MakerLine` row through the driver (`Playthrough::Session`) or
# the row itself, posts it to the letterbox, and draws it.
#
# DRAWN BY THE CABLE, AS A `//` LINE TYPED IN PLAY IS (`TurnsController#create`).
# A new line is appended to the panel's thread -- and, for a direction, to the
# log -- by its own broadcast, so every page open on the game hears it the same
# way; the answer to the request itself carries only what the sending page
# alone needs. That way a reply the Maker writes a minute later, from another
# process, arrives exactly as the line did.
class MakerLinesController < ApplicationController
  before_action :set_playthrough

  # A MESSAGE FROM THE CHAT PANE: a chat line, or a direction when it begins
  # with `//`. The answer spends the page's submission tokens, as a turn's does
  # (`turns/create.turbo_stream`), and names the line in the same header, so
  # the pane clears its box only for the line that was taken. It carries what
  # the owner's screen said as it was sent (`Playthrough::MakerLine::Context`).
  # Where the page draws no pane -- a game somebody was invited to, or a copy
  # with no letterbox (`Playthrough::MakerLine.paned?`) -- nothing is taken here.
  def create
    return head(:not_found) unless Playthrough::MakerLine.paned?(@playthrough)

    context = Playthrough::MakerLine::Context.from(params, viewer: ->(id) { pocket_kit.replay_path(id) })
    maker_line = Playthrough::Session.new(@playthrough).talk_to_maker!(params[:line], params[:request_token],
                                                                       context: context)
    return redirect_to(playthrough_path(@playthrough, anchor: "maker_panel")) if maker_line.nil?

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
  def press
    maker_line = @playthrough.maker_lines.find(params[:id])
    maker_line.press!(params[:press])
    maker_line.broadcast_redrawn!
    maker_line.made&.broadcast_drawn!

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: maker_line.places.map { |place|
          turbo_stream.replace(maker_line.dom_id_in(place), partial: "playthroughs/maker_line",
                                                            locals: { maker_line: maker_line, place: place })
        }
      end
      format.html { redirect_to playthrough_path(@playthrough, anchor: helpers.dom_id(maker_line)), status: :see_other }
    end
  rescue Playthrough::MakerLine::Refused
    head :conflict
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
