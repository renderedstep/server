require "test_helper"

# `Playthrough::RustEngine` is what Ruby knows about the Rust engine: which
# engine plays, when a turn cannot be handed to it, where its model calls go,
# how a failure is counted, and which exception an engine turn ended in. None
# of it needs the extension built; `test/lib/rust_engine_extension_test.rb` is
# what runs against the real one.
class Playthrough::RustEngineTest < ActiveSupport::TestCase
  # The suite plays Rust too, as a player does: nothing makes the Ruby loop a
  # default anywhere.
  test "the Rust engine plays unless a block asks for the Ruby reference" do
    assert_equal :rust, Playthrough::RustEngine.engine
    Playthrough::RustEngine.using(:ruby) { assert_equal :ruby, Playthrough::RustEngine.engine }
    assert_equal :rust, Playthrough::RustEngine.engine
    assert_raises(ArgumentError) { Playthrough::RustEngine.using(:python) { nil } }
  end

  test "a missing extension is an error in words, never a load error" do
    Playthrough::RustEngine.stub(:extension, nil) do
      error = Playthrough::RustEngine.unplayable

      assert_equal "not_built", error.kind
      assert_match "bin/rails engine:build", error.notice
    end
  end

  test "an open transaction is an error too: the engine writes on a connection of its own" do
    Playthrough::RustEngine.stub(:extension, Module.new) do
      # Every test here runs inside a transaction, which is exactly the case.
      assert_equal "transaction_open", Playthrough::RustEngine.unplayable.kind
    end
  end

  test "the model calls go where Ruby's go: the OpenRouter key as the Direct route" do
    unread = { classifier_endpoint: nil, classifier_model: nil, keep_refusals: true, prose: nil }
    Dir.mktmpdir do |nothing|
      with_env("POINTER_CLASSIFIER_WEIGHTS" => nothing) do
        with_env("OPENROUTER_API_KEY" => "sk-or-test", "TYPESAFE_API_KEY" => nil, "OPENROUTER_MODEL" => "some/model") do
          assert_equal({ route: "direct", key: "sk-or-test", model: "some/model", system_one: "decisions",
                         typesafe_key: nil, **unread }, Playthrough::RustEngine.models)
        end
        with_env("OPENROUTER_API_KEY" => nil, "TYPESAFE_API_KEY" => "ts-test") do
          assert_equal({ route: "none", key: nil, model: nil, system_one: "typesafe", typesafe_key: "ts-test", **unread },
                       Playthrough::RustEngine.models)
        end
        assert_equal({ route: "none", key: nil, model: nil, system_one: "off", typesafe_key: nil, **unread },
                     Playthrough::RustEngine.models)
      end
    end
  end

  # The keys switch Jev for the other readers and never the classifier's.
  test "the classifier's reader is its address and its weights' digest, whatever the keys say" do
    Dir.mktmpdir do |weights|
      File.binwrite(File.join(weights, "pointer.pt"), "weights")
      digest = "pointer-#{Digest::SHA256.hexdigest("weights").first(16)}"
      with_env("POINTER_CLASSIFIER_WEIGHTS" => weights, "POINTER_CLASSIFIER_URL" => "http://127.0.0.1:3200/") do
        models = Playthrough::RustEngine.models
        assert_equal [ "http://127.0.0.1:3200/", digest ], models.values_at(:classifier_endpoint, :classifier_model)
        assert_equal "off", models[:system_one]
        assert_predicate PointerClassifierAgent, :configured?
      end
      with_env("POINTER_CLASSIFIER_WEIGHTS" => weights) do
        assert_not_predicate PointerClassifierAgent, :configured?, "no address is no reader"
      end
    end
  end

  # A refused line is the player's own words, so it is kept only for the person
  # building the game: the debug view's switch, local by default.
  test "the engine is asked to keep refused lines exactly where the debug view is on" do
    assert Playthrough::RustEngine.models[:keep_refusals], "local, so the builder's own"
    with_env("TA_DEBUG_VIEW" => "0") { assert_equal false, Playthrough::RustEngine.models[:keep_refusals] }
    with_env("TA_DEBUG_VIEW" => "1") { assert_equal true, Playthrough::RustEngine.models[:keep_refusals] }
  end

  test "the prose route is in the document only when it is on, beside the OpenRouter route it leaves alone" do
    with_env("OPENROUTER_API_KEY" => "sk-or-test", "TA_PROSE_ROUTE" => "hub", "TA_PROSE_HUB_KEY" => "hub-test") do
      models = Playthrough::RustEngine.models
      assert_equal [ "direct", "sk-or-test" ], models.values_at(:route, :key)
      assert_equal({ url: "http://127.0.0.1:8317/v1/chat/completions", key: "hub-test", model: "claude-haiku-5-5",
                     body: { reasoning_effort: "none", max_tokens: ProseRoute::MAX_TOKENS } }, models[:prose])
    end
    with_env("OPENROUTER_API_KEY" => "sk-or-test", "TA_PROSE_HUB_KEY" => "hub-test") do
      assert_nil Playthrough::RustEngine.models[:prose], "a key alone turns nothing on"
    end
  end

  test "a model is configured exactly when the models document takes the Direct route" do
    with_env("OPENROUTER_API_KEY" => "sk-or-test", "TYPESAFE_API_KEY" => nil) do
      assert_predicate Playthrough::RustEngine, :model_configured?
    end
    with_env("OPENROUTER_API_KEY" => nil, "TYPESAFE_API_KEY" => "ts-test") do
      assert_not_predicate Playthrough::RustEngine, :model_configured?, "System One alone narrates nothing"
    end
    assert_not_predicate Playthrough::RustEngine, :model_configured?
  end

  test "the sweep's guard stops a live models document being built" do
    EngineSweep.without_a_model do
      assert_raises(EngineSweep::ModelCalled) { Playthrough::RustEngine.models }
    end
    assert_nil Playthrough::RustEngine.live_models_guard
  end

  test "a turn the engine could not play is logged, counted and published, and says nothing of a key" do
    events = []
    subscriber = ActiveSupport::Notifications.subscribe("failure.rust_engine") { |*, payload| events << payload }
    log = StringIO.new
    before = Playthrough::RustEngine.failures.fetch("unsupported", 0)
    error = Playthrough::RustEngine::EngineError.new(:unsupported, "this engine does not play an offer yet")
    with_env("OPENROUTER_API_KEY" => "sk-or-secret") do
      with_logger(Logger.new(log)) { Playthrough::RustEngine.failed!(error) }
    end

    assert_equal before + 1, Playthrough::RustEngine.failures.fetch("unsupported")
    assert_equal [ { kind: "unsupported", message: "this engine does not play an offer yet" } ], events
    assert_match "a turn failed (unsupported): this engine does not play an offer yet", log.string
    assert_no_match "sk-or-secret", log.string
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  test "an engine turn ends in the Ruby engine's own exception, so the player is told the same thing" do
    raised = ->(kind, failure = nil) { Playthrough::RustEngine.exception_for("kind" => kind, "failure" => failure, "message" => "m") }

    assert_kind_of BaseAgent::CrisisResponseError, raised.call("model", "crisis")
    assert Playthrough::Session.ending_for(raised.call("model", "crisis")).safety_notice
    assert_kind_of BaseAgent::NoModelConfiguredError, raised.call("model", "no_model")
    assert_equal Playthrough::SetupNotice::UNFINISHED, Playthrough::Session.ending_for(raised.call("model", "no_model")).error
    assert_kind_of BaseAgent::UnauthorizedProviderError, raised.call("model", "unauthorized")
    assert_kind_of BaseAgent::RefusalError, raised.call("model", "refused")
    assert_kind_of BaseAgent::SchemaIgnoredError, raised.call("model", "schema_ignored")
    assert_kind_of Playthrough::RustEngine::ModelFailed, raised.call("model", "provider")
    assert_equal Playthrough::TurnFailureNotice::MESSAGE, Playthrough::Session.ending_for(raised.call("model", "provider")).error
    assert_kind_of Playthrough::RustEngine::ProviderUnavailable, raised.call("model", "unavailable")
    assert_kind_of Playthrough::Command::InterruptedError, raised.call("interrupted")
    assert_kind_of Playthrough::Command::PreviouslyFailedError, raised.call("previously_failed")
    assert_kind_of Interrupt, raised.call("stopped")
    assert_kind_of Playthrough::RustEngine::EngineError, raised.call("unsupported")
    assert_equal "The engine could not play that turn: m", Playthrough::Session.ending_for(raised.call("panicked")).error
  end

  private

  def with_env(values)
    saved = values.keys.to_h { |key| [ key, ENV[key] ] }
    values.each { |key, value| ENV[key] = value }
    yield
  ensure
    saved.each { |key, value| ENV[key] = value }
  end

  def with_logger(logger)
    saved = Rails.logger
    Rails.logger = logger
    yield
  ensure
    Rails.logger = saved
  end
end
