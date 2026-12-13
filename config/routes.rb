Rails.application.routes.draw do
  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # THE ENGINE API, drawn in every mode. docs/protocol/v1.md is the contract;
  # `Api::V1::BaseController` has who may reach what.
  namespace :api, defaults: { format: :json } do
    namespace :v1 do
      get "/", to: "service#show", as: :service
      resources :worlds, only: [ :index ]
      resources :games, only: [ :index, :create, :show ] do
        resources :turns, only: [ :create ] do
          resources :events, only: [ :index ], controller: "turn_events"
        end
        post "interruptions/:turn_id/acknowledge", to: "interruptions#acknowledge", as: :acknowledge_interruption
      end
    end
  end

  # THE MODEL RELAY, drawn in every mode: OpenRouter's two routes under
  # /relay/openrouter, for invited players and under their monthly cap. The
  # paths are OpenRouter's own so a client changes only its base URL; see
  # `Relay` for the design and `Relay::OpenrouterController` for the order of
  # the checks.
  scope "relay/openrouter", module: :relay, as: :relay, format: false do
    post "api/v1/chat/completions", to: "openrouter#chat_completions", as: :chat_completions
    post "api/alpha/decisions", to: "openrouter#decisions", as: :decisions
  end

  # HOSTED, THAT IS ALL THERE IS: see `config.x.hosted_api_only` in
  # config/application.rb. Everything below is the browser's and the
  # maintainer's, and none of it has a login.
  next if Rails.configuration.x.hosted_api_only

  # A NOTE TO THE MAINTAINER, handed to the command `FEEDBACK_COMMAND` names:
  # pocket-kit's feedback endpoint, POST /pocket-kit/feedback. Drawn
  # unconditionally and gated by config/initializers/pocket_kit.rb, like the
  # debug view.
  mount PocketKit::Engine, at: "/pocket-kit"

  # A SCENE AS A REN'PY VISUAL NOVEL: the folders `rake renpy:build` wrote,
  # served as files, with `/renpy/` listing them. Nothing here builds anything;
  # see `Renpy::Files`.
  mount Renpy::Files.new, at: "/renpy"

  # The browser interface only *plays* stories. Generating them is still
  # `rake game:new[premise]`.
  resources :playthroughs, only: [ :index, :create, :show ] do
    # A turn is enqueued here and broadcast back over Action Cable by
    # NarrationJob, so there is no streaming endpoint to route to any more.
    resources :turns, only: [ :create ] do
      post :acknowledge_interruption, on: :collection
      # LETTING THE GAME ACT, in a game the player narrates: a turn like a
      # typed one, whose act the engine picks. See `TurnsController#act`.
      post :act, on: :collection
      # "NOT YET", to the ending the story offers once every goal is met. See
      # `TurnsController#put_off_ending`.
      post :put_off_ending, on: :collection
    end

    # HERE IS MY PARAGRAPH, in a game the player narrates: kept beside the
    # turn the game chose and checked against its facts. See
    # `ParagraphsController`.
    resources :paragraphs, only: [ :create ]

    # WRITING MODE: keep, edit or rewrite a model's draft of one paragraph of
    # the log, in a game no invited player plays. Addressed by the turn, like
    # the verdict: there is one such row per (playthrough, scene). See
    # `ParagraphsController#revise`.
    post "paragraphs/:scene_id/revision", to: "paragraphs#revise", as: :paragraph_revision

    # WRITING MODE: keep, edit or rewrite what one person said on a
    # conversation turn -- one such row per (playthrough, scene, person), so
    # addressed by the turn and the person. See `ParagraphsController#revise_line`.
    post "paragraphs/:scene_id/lines/:character_id/revision", to: "paragraphs#revise_line", as: :line_revision

    # WRITING MODE: the owner's story so far -- every line of the game by
    # place and then by person, each with the same three controls, which post
    # to the two routes above. See `StorySoFarController`.
    get "story-so-far", to: "story_so_far#show", as: :story_so_far

    # A PRESS ON THE MAKER'S ANSWER to a `//` line: one button out of the
    # answer's closed set, kept on the line as a record. See
    # `MakerLinesController`.
    post "maker_lines/:id/press", to: "maker_lines#press", as: :maker_line_press

    # THE CHAT PANEL: a message to the Maker (a direction when it begins with
    # `//`), and the sit-down switch. See `MakerLinesController`.
    post "maker_lines", to: "maker_lines#create", as: :maker_lines
    post "maker_lines/seat", to: "maker_lines#seat", as: :maker_seat

    # PUTTING THE GAME BACK AT ONE OF ITS ARRIVALS, from the Maker pane's list.
    # See `CheckpointsController`.
    post "checkpoints/:id/restore", to: "checkpoints#restore", as: :checkpoint_restore

    # THE CAPTAIN'S VERDICT ON ONE TURN, addressed by the turn rather than by a
    # row id -- there is at most one per (playthrough, scene), so recording and
    # amending are the same POST and the play page never has to carry an id it
    # would not have before the first click. Drawn unconditionally and gated in
    # the controller, like the debug view below and on the same flag.
    resources :feedbacks, only: [ :create, :destroy ], param: :scene_id

    # The window into the machine. Drawn unconditionally and gated in the
    # controller, so the path helper exists in every environment and the page
    # exists in none but the ones `Playthrough::Debug.enabled?` allows.
    get "debug", to: "debug#show"

    # THE MACHINERY BEHIND ONE TURN, a turn at a time; no longer linked from
    # the play page. Addressed by the turn rather than by an id of its own, like
    # the verdict above and for the same reason: there is exactly one of these
    # per (playthrough, scene) and it is resolved against
    # `Playthrough#scene_chain` rather than found. Drawn unconditionally and
    # gated on the same flag as the two above.
    get "machinery/:scene_id", to: "machinery#show", as: :machinery

    # THE PICTURE OF THE WORLD, with the party on it. Same gate and same layout
    # as `debug` above; see `MapController` for why there are two ways in.
    get "map", to: "map#show"
  end

  # THE SAME PICTURE WITHOUT A GAME ON IT -- the durable world alone, which is
  # what there is to look at after `rake game:new` and before anybody has
  # played. Not `resources :stories`: the browser interface does not have a
  # story resource and this is not the beginning of one, it is the debug
  # surface's second door.
  #
  # This is where a browser debug surface is documented rather than the README,
  # and it is documented by pointing: `Story::Map`'s header says what the page
  # draws, `MapController`'s says who links here and which of those links
  # carries a gate of its own. Nothing is reachable any way in unless
  # `Playthrough::Debug.enabled?`, the flag `MapController` gates this endpoint
  # on: on in development, `TA_DEBUG_VIEW` anywhere else. Take a world's id from
  # `rake game:list` to type the URL directly.
  get "stories/:story_id/map", to: "map#show", as: :story_map

  # THE REALIZATION LAB -- a kind of place typed, drawn, watched in sequence,
  # judged, and counted against what the captain said the picks should be.
  #
  # Drawn unconditionally and gated in the controllers, like the debug surface
  # above and on the same flag (`Playthrough::Debug.enabled?`), so the path
  # helpers exist in every environment and the pages exist in none but the ones
  # that flag allows.
  #
  # THE ONE THING THESE ROUTES ENFORCE is that a GET never buys a model call:
  # drawing a sample is `POST /lab/kinds/:kind_id/samples` and nothing else in
  # the app reaches `Lab::Realization::Runner`. `Lab::Realization`'s header is
  # the design; `Lab::SamplesController`'s says why the spend is a POST.
  #
  # AND THE EXITS LAB IS THE SAME RULE ONE NAMESPACE DOWN: drawing is
  # `POST /lab/exits/vantages/:vantage_id/samples` and nothing else in the app
  # reaches `Lab::Exits::Runner`. Its own segment rather than a fourth resource
  # beside `kinds`, because both labs draw a thing called a SAMPLE and two
  # `lab_sample_path` helpers cannot both exist -- and because the captain asked
  # for the page at `/lab/exits`, which the alias below is.
  namespace :lab do
    resources :kinds, only: [ :index, :show, :create, :update, :destroy ] do
      resources :samples, only: [ :create ]
    end
    resources :samples, only: [ :show, :update ]

    get "exits", to: "exits/vantages#index", as: :exits

    namespace :exits do
      resources :vantages, only: [ :index, :show, :create, :update, :destroy ] do
        resources :samples, only: [ :create ]
        # ONE ENDPOINT FOR BOTH HALVES OF WHAT HE SAYS ABOUT A PLACE, and it is a
        # POST because the row may not exist yet: he types an expectation for a
        # place no draw has named, or judges one a draw just did, and
        # `Lab::Exits::Vantage#judge!` finds or creates the row by its natural
        # key either way. `Lab::Exits::Judgement`'s header has why the two halves
        # share a row -- and neither half buys a model call, so the POST spends
        # nothing.
        resources :judgements, only: [ :create ]
      end
      resources :samples, only: [ :show, :update ]
    end
  end

  # THE ONE STORY'S START PAGE, in a copy of the app run for one story
  # (`SINGLE_STORY`; see `SingleStory`). Drawn unconditionally and a 404
  # without the setting, like the debug surface above.
  get "start", to: "playthroughs#start", as: :start

  root "playthroughs#index"
end
