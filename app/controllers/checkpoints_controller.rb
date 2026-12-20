# PUTTING A GAME BACK AT ONE OF ITS TURNS, from the Maker pane's list
# (`playthroughs/_maker_checkpoints`). The restore is the driver's
# (`Playthrough::Session#restore!`); nothing here plays a turn or asks a model
# anything.
#
# ONLY WHERE THE MAKER IS ON (`Playthrough::MakerLine.paned?`), as the pane is:
# going back is how the owner sees a change the Maker made, and a game anybody
# else plays has neither the pane nor this.
#
# THE WHOLE LOG IS ANOTHER ONE AFTERWARDS, so the page is sent to itself
# afresh rather than redrawn in pieces, and every other page open on the game
# is sent the same page over the cable (`NarrationJob.redraw`). A restore refused -- a turn still being
# told -- writes nothing, and the list is redrawn with why.
class CheckpointsController < ApplicationController
  before_action :set_playthrough

  def restore
    return head(:not_found) unless Playthrough::MakerLine.paned?(@playthrough)

    restored = Playthrough::Session.new(@playthrough).restore!(@playthrough.checkpoints.find(params[:id]).id)
    NarrationJob.redraw(restored)
    redirect_to playthrough_path(@playthrough), status: :see_other
  rescue Playthrough::Checkpoint::Restore::Refused => e
    respond_to do |format|
      format.turbo_stream do
        render status: :conflict,
               turbo_stream: turbo_stream.replace(Playthrough::Checkpoint::LIST, partial: "playthroughs/maker_checkpoints",
                                                                                 locals: { playthrough: @playthrough, refusal: e.message })
      end
      format.html { redirect_to playthrough_path(@playthrough, anchor: "maker_panel"), status: :see_other }
    end
  end

  private

  def set_playthrough
    @playthrough = Playthrough.find(params[:playthrough_id])
  end
end
