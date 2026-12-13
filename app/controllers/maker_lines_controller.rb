# A PRESS ON THE MAKER'S ANSWER: the owner's choice out of the buttons the
# answer's kind offers (`Playthrough::MakerLine::BUTTONS`), kept on the line as
# a record and posted to the letterbox, never typed prose for anything to parse.
# The row refuses a press its kind does not offer, a second press and a press on
# a line nobody has answered; this only says so.
#
# The line is redrawn where it stands, for every page open on the game over the
# cable and for this one in the answer, and nothing else on the page moves: a
# press plays no turn and asks no model anything.
class MakerLinesController < ApplicationController
  def press
    playthrough = Playthrough.find(params[:playthrough_id])
    maker_line = playthrough.maker_lines.find(params[:id])
    maker_line.press!(params[:press])
    maker_line.broadcast_redrawn!

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.replace(maker_line, partial: "playthroughs/maker_line",
                                                              locals: { maker_line: maker_line })
      end
      format.html { redirect_to playthrough_path(playthrough, anchor: helpers.dom_id(maker_line)), status: :see_other }
    end
  rescue Playthrough::MakerLine::Refused
    head :conflict
  end
end
