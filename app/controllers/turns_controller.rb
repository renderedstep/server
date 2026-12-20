class TurnsController < ApplicationController
  # Set on the answer to a submission that was a line to the Maker, naming it.
  MAKER_LINE_HEADER = "X-Maker-Line".freeze

  # Letting go of an old interruption is `Playthrough::Session`'s; see
  # `#acknowledge_interruption!` for what it may and may not close.
  def acknowledge_interruption
    playthrough = Playthrough.find(params[:playthrough_id])
    Playthrough::Session.new(playthrough).acknowledge_interruption!(params[:command_id])
    redirect_to playthrough_path(playthrough, anchor: "bottom"), status: :see_other
  end

  # "Not yet" to the ending the story offers is `Playthrough::Session`'s; see
  # `#put_off_ending!`. No turn is played, so the page is simply drawn again --
  # here by the redirect, and on every other page open on the game by the
  # cable (`NarrationJob.redraw`).
  def put_off_ending
    playthrough = Playthrough.find(params[:playthrough_id])
    Playthrough::Session.new(playthrough).put_off_ending!
    NarrationJob.redraw(playthrough.reload)
    redirect_to playthrough_path(playthrough, anchor: "bottom"), status: :see_other
  end

  # Takes the player's typed command, hands the turn to a background job, and
  # acknowledges the submission immediately. The job broadcasts the pending
  # page, prose and final page in order while it owns the turn's process lock.
  #
  # The request does NOT run the turn. That is the point of the job:
  #
  #   * a turn outlives its connection -- close the tab mid-narration and the
  #     generation carries on, where `ActionController::Live` used to kill it;
  #   * no Puma thread is held for the twenty to thirty seconds a narration
  #     takes, where SSE held one for the whole of it and three readers stalled
  #     the site on a default 3-thread Puma.
  #
  # THE HTTP RESPONSE MUST NOT REPLACE THE LOG. A grammar command or factual
  # fallback can finish before this response reaches the browser; a pending
  # page sent here would then erase the completed turn and strand the input.
  # What it does send is one spent submission token, replaced by a fresh one
  # (`turns/create.turbo_stream`), which is what makes a SECOND submit of the
  # same line a second turn rather than a redelivery of the first. The
  # non-Turbo path gets the same thing out of the redirect's re-render.
  #
  # ORDER IS THE ROW'S, NOT THIS ACTION'S. Two lines can be accepted while a
  # turn is still running, and `config/queue.yml` runs three worker threads, so
  # the jobs can reach `GameLock` in either order. `playthrough_commands.id` is
  # the accepted order and `Playthrough::Turn#play` plays up to its own row in
  # that order -- see both headers.
  def create
    playthrough = Playthrough.find(params[:playthrough_id])
    submission = Playthrough::Session.new(playthrough).accept!(params[:command], params[:request_token])

    # Nothing typed is not a turn. Send the player back to an untouched page
    # rather than enqueuing a job to narrate the empty string.
    if submission.nil?
      redirect_to playthrough_path(playthrough)
      return
    end

    # A LINE TO THE MAKER IS NOT A TURN (`Playthrough::MakerLine`): nothing is
    # enqueued, and it is drawn in the Maker's panel at once over the cable --
    # never in the story's log. The header tells `play.js` not to echo it as
    # a turn, and to say briefly that it went to the Maker instead.
    if submission.is_a?(Playthrough::MakerLine)
      submission.broadcast_drawn! if submission.previously_new_record?
      response.headers[MAKER_LINE_HEADER] = submission.id.to_s
    else
      NarrationJob.perform_later(playthrough.id, submission.command, submission.request_token)
    end
    @request_token = SecureRandom.uuid

    respond_to do |format|
      format.turbo_stream
      # Without Turbo -- scripts blocked, or the module still loading -- the turn
      # still runs; the player just has to reload to read it. The job is already
      # enqueued by the time we get here.
      format.html { redirect_to playthrough_path(playthrough, anchor: "bottom") }
    end
  rescue ActiveRecord::RecordInvalid
    head :conflict
  rescue Player::Allowance::LimitReached
    # A game an API player owns, typed into from the browser: the allowance
    # binds here too, and nothing was written.
    head :payment_required
  end

  # LETTING THE GAME ACT, in a game the player narrates: accepted and handed to
  # the job exactly as a typed line is (`#create`), with the engine's own line
  # (`Playthrough::Session#act!`) -- so the job, the broadcast, the token and
  # the order are all `#create`'s. A game told any other way takes nothing.
  def act
    playthrough = Playthrough.find(params[:playthrough_id])
    submission = Playthrough::Session.new(playthrough).act!(params[:request_token])
    if submission.nil?
      redirect_to playthrough_path(playthrough)
      return
    end

    NarrationJob.perform_later(playthrough.id, submission.command, submission.request_token)
    @request_token = SecureRandom.uuid

    respond_to do |format|
      format.turbo_stream { render :create }
      format.html { redirect_to playthrough_path(playthrough, anchor: "bottom") }
    end
  rescue ActiveRecord::RecordInvalid
    head :conflict
  rescue Player::Allowance::LimitReached
    head :payment_required
  end
end
