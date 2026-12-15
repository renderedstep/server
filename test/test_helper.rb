ENV["RAILS_ENV"] ||= "test"

# THE SUITE RUNS IN A DECLARED ENVIRONMENT, not in whoever's shell started it
# and not in whoever's `.env`. Every one of these changes how the app behaves,
# all of them are things a person working on this app legitimately has in `.env` or
# `.envrc`, and a test that reads one is asserting against a value it did not
# author:
#
#   OPENROUTER_API_KEY         `BaseAgent.default_model_options` puts the hosted
#                              models first when it is present, so tests that
#                              pin the answering model to a local one fail, and
#                              `RubyLLM.config.openrouter_api_key` is set from
#                              it at boot, so a test expecting an unconfigured
#                              provider to raise gets no exception. Three tests
#                              failed exactly this way for a worker with a key
#                              in their shell.
#   OPENROUTER_MODEL           prepended to `REMOTE_MODEL_IDS`.
#   TA_DEBUG_VIEW              `Playthrough::Debug.enabled?` obeys it in either
#                              direction, so `TA_DEBUG_VIEW=0` turns the whole
#                              debug view off and every test of it red.
#   TA_CHAT_KEEP_TURNS         both are read into `Chat` constants at class-load
#   TA_CHAT_HISTORY_EXCHANGES  time, which is why the first pass is BEFORE the
#                              require.
#   TYPESAFE_API_KEY           together with `OPENROUTER_API_KEY`,
#                              `SystemOneAgent.configured?` is the whole of the
#                              System One cascade's switch, so a worker with
#                              either key in their shell would run every
#                              classifier test through a second model reader and
#                              a live network call. The keyless path is the one
#                              the suite asserts; a test that wants the cascade
#                              sets a key itself and puts it back (see
#                              `Playthrough::ClassifierPathsTest#with_key`).
#                              `OPENROUTER_API_KEY` is already cleared above for
#                              BaseAgent; both must stay cleared for System One.
#   POINTER_CLASSIFIER_URL     the classifier's local reader
#   POINTER_CLASSIFIER_WEIGHTS (`PointerClassifierAgent`): with an address and
#   POINTER_CLASSIFIER_PYTHON  weights, a live models document names a reader
#                              a test did not start. A test that wants one sets
#                              them itself.
#   RELAY_OPENROUTER_API_KEY   `Relay.configured?` is the whole of the model
#                              relay's switch; the relay tests set a fake key
#                              themselves and stub the upstream.
#   ERRORS_COMMAND             pocket-kit's error reports: set, every test that
#                              fails a job or a request on purpose runs the
#                              owner's real command. PocketKitErrorsTest sets a
#                              recording script itself.
#   SINGLE_STORY               `SingleStory.on?`: set, the browser interface is
#                              one story and every other is a 404. SingleStoryTest
#                              sets it itself.
#   WRITING_MODE               `WritingMode.on?`: `off` takes the game the player
#                              narrates off Play and 404s a request for one.
#                              WritingModeTest sets it itself.
#   TA_PROSE_ROUTE             `ProseRoute`: on, a live models document sends the
#   TA_PROSE_MODEL             turn's prose to the owner's Claude hub. Tests set
#   TA_PROSE_HUB_URL           them themselves, against a stand-in hub.
#   TA_PROSE_HUB_KEY
#   TA_PROSE_EFFORT
#
# It takes TWO passes, and the second one is not belt-and-braces. `dotenv-rails`
# is in the `:development, :test` group, so it loads `.env` while
# `config/environment` boots -- and dotenv declines to override only the keys it
# finds already set. Deleting them beforehand therefore *hands it* the opening
# to put them straight back, which is exactly what it does: with the first pass
# alone, `ENV["OPENROUTER_API_KEY"]` and `RubyLLM.config.openrouter_api_key` are
# both populated again by the time the first test runs, on any checkout with a
# `.env`. Measured, not assumed. So: once before the require, for the constants
# frozen at class-load time, and once after it, for dotenv.
#
# A test that wants one of these sets it itself and puts it back -- see
# `BaseAgentTest#with_env` and `Playthrough::DebugTest#with_env`.
declare_environment = lambda do
  %w[
    OPENROUTER_API_KEY OPENROUTER_MODEL TA_DEBUG_VIEW
    TA_CHAT_KEEP_TURNS TA_CHAT_HISTORY_EXCHANGES TYPESAFE_API_KEY RELAY_OPENROUTER_API_KEY
    POINTER_CLASSIFIER_URL POINTER_CLASSIFIER_WEIGHTS POINTER_CLASSIFIER_PYTHON ERRORS_COMMAND
    SINGLE_STORY WRITING_MODE TA_PROSE_ROUTE TA_PROSE_MODEL TA_PROSE_HUB_URL TA_PROSE_HUB_KEY
    TA_PROSE_EFFORT
  ].each { |key| ENV.delete(key) }
end

declare_environment.call
require_relative "../config/environment"
declare_environment.call

# And the copy the initializer already took, because `config/initializers/ruby_llm.rb`
# ran during that require. A test that wants a key configured sets it on
# `RubyLLM.config` itself and restores it (see `with_openrouter_key` in
# `test/models/chat_test.rb`).
RubyLLM.config.openrouter_api_key = nil

# THE SUITE PLAYS THE RUST ENGINE, as a player does. The engine plays on a
# connection of its own, so it can neither see into nor write past the
# transaction an ordinary test runs in: a test that plays a turn runs on a
# scratch copy of the database instead (`PlaysOnRust`, and the engine sweep's
# own `EngineSweep::Parity::InProcess`). A test of the Ruby turn loop itself
# builds a `Playthrough::Turn` by name.

require "rails/test_help"
require "minitest/mock"
require_relative "support/fake_agent"
require_relative "support/fake_system_one"
require_relative "support/realizing_agent"
require_relative "support/schema_assertions"
require_relative "support/offline_exchange"
require_relative "support/refusal_corpus_skeleton"
require_relative "support/forkable_world"
require_relative "support/protocol_v1"
require_relative "support/engine_moment"
require_relative "support/plays_on_rust"
require_relative "support/engine_records"
require_relative "support/fake_fal"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Include FactoryBot methods
    include FactoryBot::Syntax::Methods

    # A SCRATCH COPY IS NEVER INSIDE A TEST'S TRANSACTION. The sweep walks the
    # Rust engine on a copy of this database (`EngineSweep::Parity.on_database`),
    # committing every step so the engine, on a connection of its own, reads
    # it; the copy is deleted when the walk is done.
    skip_transactional_tests_for_database EngineSweep::Parity::SCRATCH.to_sym

    # RubyLLM's model registry is a process-wide memoized snapshot:
    # `RubyLLM::Models.instance` is built once, out of the
    # `ruby_llm_models` table, and
    # falls back to the registry JSON the gem ships only when that table is
    # empty. Tests create registry rows inside transactions that roll back, so
    # whichever test touches `RubyLLM.models` first freezes the registry for
    # every test after it in the same process -- and if it did so while the
    # table held only its own rows, later tests resolving a different model
    # name get a ModelNotFoundError for a row they just created. That made
    # model resolution depend on test order and on which parallel worker a test
    # landed in.
    #
    # Dropping the memo before each test makes every test resolve against the
    # rows it created itself. The registry reloads lazily, so a test that never
    # resolves a model pays nothing for this.
    setup { RubyLLM::Models.instance_variable_set(:@instance, nil) }

    # A THING ON THE FLOOR OF A ROOM, IN ONE GAME -- the world's own row and this
    # playthrough's copy of it, taken the way the turn loop takes it.
    #
    # Since the captain's ruling of 2026-09-04 the closed set `take` resolves
    # against is the PLAYTHROUGH layer (`Playthrough#items_lying_in`), and
    # `create(:item, :lying, ...)` writes the WORLD layer -- the template a game
    # copies from. A test that wrote only the template would be asserting
    # against a room this party has never seen. So this writes the template and
    # then calls `Item::Snapshot`, which is the same statement
    # `Playthrough::Turn#play` and `#move_to` make, and returns the copy the
    # loop will actually resolve.
    def lying_here(playthrough, location, *traits, **attributes)
      create(:item, :lying, *traits, location: location, **attributes)
      Item::Snapshot.new(playthrough).of_the_room!(location)
      playthrough.items_lying_in(location).order(:id).last
    end

    # A DATABASE THAT CARRIES TWO PLACES ANSWERING TO ONE NAME. The unique
    # index on `locations (story_id, lower(name))` stops one being written now,
    # but a database can carry rows from before it, and the checks that report
    # them (the doctor's `duplicate_locations`, the sweep's name invariants)
    # still have to be tested on one. SQLite drops an index inside a
    # transaction, so it comes back when the test's transaction rolls back.
    def without_the_location_name_index
      Location.connection.remove_index(:locations, name: "index_locations_on_story_id_and_lower_name")
    end

    # Add more helper methods to be used by all tests here...
  end
end
