require "test_helper"

# Somebody beside the player's own put on or take off, narrated: the kept set
# is held to today's corpus and to the reaction requests the engine builds for
# it, without buying a call.
class Eval::Prompt::ReactionKeptSetTest < ActiveSupport::TestCase
  test "kept requests and staged facts still match HEAD without buying calls" do
    captured = Eval::Prompt::Reaction.capture
    assert_equal Eval::Prompt::Reaction.identity(captured), kept.request_identity
    shared = Eval::Prompt::RequestVersion.offline(Eval::Prompt.corpus("reaction"))
    assert_equal kept.request_identity, shared.fetch(:request_identity)
    assert_equal kept.prompt_digest, shared.fetch(:prompt_digest)
    assert_equal Eval::Prompt.digest(Eval::Prompt.corpus("reaction")), kept.corpus_digest
    assert_equal Eval::Noise::MIN_RUNS, kept.reps
    assert_equal [ "mistralai/mistral-medium-3-5" ], kept.arms
    assert_equal kept.arms, kept.answered_by
    assert_equal captured.keys, kept.prompt_shapes.keys
    assert_equal Eval::Prompt.corpus("reaction").size * kept.reps, kept.rows.size
    kept.rows.each do |row|
      prompt = captured.fetch(row.fetch("shape")).fetch("request")[:user]
      assert_equal prompt, row.fetch("prompt"), row.fetch("id")
      assert_includes prompt, "Also on this turn, recorded by the game, and to be told:"
      assert_match(/\((?:put on|taken off) just now, on this turn\)/, prompt)
      assert_equal 1, row.fetch("calls")
      assert_nil row["error"]
    end
  end

  test "the before side sent the earlier wording on the same corpus" do
    before = Eval::Prompt::Result.load(Eval.kept_root.join("#{Eval::Prompt::Reaction::BASELINE}-before"))
    assert_equal kept.corpus_digest, before.corpus_digest
    assert_not_equal kept.request_identity, before.request_identity
    before.rows.each { |row| assert_includes row.fetch("prompt"), "What else happened here, recorded by the game:" }
  end

  test "warmup and measured calls have token receipts inside the authorization" do
    receipts = JSON.parse(directory.join("receipts.json").read)
    rows = kept.rows + kept.warmups.map { |row| row.fetch("reading") }
    input = rows.sum { |row| row.fetch("input_tokens") }
    output = rows.sum { |row| row.fetch("output_tokens") }
    assert_equal rows.size, receipts.fetch("calls")
    assert_equal input, receipts.fetch("input_tokens")
    assert_equal output, receipts.fetch("output_tokens")
    actual = (input * receipts.fetch("input_per_million") + output * receipts.fetch("output_per_million")) / 1_000_000.0
    assert_in_delta actual, receipts.fetch("actual_usd"), 1e-12
    assert_operator actual, :<=, receipts.fetch("authorized_usd")
    assert receipts.fetch("includes_warmup")
  end

  test "the manifest includes the instrumentation and the kept evidence" do
    paths = %w[lib/eval/prompt/reaction.rb lib/eval/prompt/reaction/stage.rb lib/eval/prompt/reaction/bench.rb
               test/fixtures/files/prompt_reaction_corpus.yml]
    paths += %w[prompt.json receipts.json README.md].map { |file| "db/eval/#{Eval::Prompt::Reaction::BASELINE}/#{file}" }
    paths.each { |path| assert_includes Eval::MEASUREMENT_FILES, path }
  end

  test "the corpus validates" do
    assert_empty Eval::Prompt.corpus("reaction").problems
  end

  private

  def directory = Eval.kept_root.join(Eval::Prompt::Reaction::BASELINE)
  def kept = @kept ||= Eval::Prompt::Result.load(directory)
end
