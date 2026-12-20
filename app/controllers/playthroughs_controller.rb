class PlaythroughsController < ApplicationController
  # In a copy for one story (`SingleStory`) the root is that story: the
  # owner's game in progress, or the page that starts one.
  def index
    if SingleStory.on?
      game = SingleStory.open_game
      return redirect_to(playthrough_path(game, anchor: "bottom")) if game

      return start
    end

    @stories = Story.includes(:universe, :locations, :characters, :protagonist).order(:created_at)
    @playthrough = current_playthrough
  end

  # THE ONE STORY'S START PAGE, `GET /start`: what the root shows when there
  # is no game in progress, and where the play page's way back goes, since the
  # root would send it straight back into the game. The same Play form the
  # story list has, so there is still exactly one way a game is started. Only
  # in a copy for one story; without `SINGLE_STORY` there is no such page.
  def start
    raise ActionController::RoutingError, "Not Found" unless SingleStory.on?

    @story = SingleStory.story
    @playthrough = SingleStory.open_game
    render :start
  end

  # Starting a game is `Playthrough::Session.begin!`; this binds the cookie to
  # it, or sends the player back with the sentence that says why not. The mode
  # is the player's choice at Play, and a value that is not one of
  # `Playthrough::MODES` -- or none, as every older form sends -- is narrated.
  # A mode this copy does not start (`WritingMode`) is a 404.
  def create
    mode = params[:mode].presence_in(Playthrough::MODES) || "narrated"
    raise ActionController::RoutingError, "Not Found" unless mode.in?(WritingMode.modes)

    start = Playthrough::Session.begin!(Story.find(params[:story_id]), mode: mode)
    unless start.started?
      redirect_to stories_home_path, alert: start.refusal
      return
    end

    # Deliberately starting a playthrough takes the session over; merely
    # looking at one (below) does not.
    session[:playthrough_token] = start.playthrough.token
    redirect_to start.playthrough
  end

  # The log, the location line and the input, all rendered by the same partial
  # `NarrationJob` broadcasts when a turn finishes -- so a plain load, a Resume
  # link and the end of a turn all produce the same page.
  #
  # A LOAD IN THE MIDDLE OF A TURN draws that turn as in flight -- its line,
  # the cursor, no box -- exactly as the job's start does, so the rest of its
  # prose streams onto this page and its end replaces it
  # (`Playthrough::Session#in_flight`).
  def show
    @playthrough = Playthrough.find(params[:id])
    driver = Playthrough::Session.new(@playthrough)
    @in_flight = driver.in_flight
    @ending = driver.last_ending
    bind_session_to(@playthrough)
  end

  private

  # There is no login and no user model: a single unguessable token in the
  # cookie is the whole of the binding, and it is what "Resume" on the index
  # follows. `||=` so that opening someone else's playthrough URL does not
  # throw away the one this session is actually playing.
  def bind_session_to(playthrough)
    session[:playthrough_token] ||= playthrough.token
  end

  def current_playthrough
    token = session[:playthrough_token]
    Playthrough.find_by(token: token) if token.present?
  end
end
