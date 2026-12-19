require "test_helper"

# Somebody in another room shouting to the player to come back, held on a
# staged moment and narrated: the kept set is held to today's corpus and to
# the requests the engine builds for it, without buying a call.
class Eval::Prompt::ShoutKeptSetTest < ActiveSupport::TestCase
  THEN = /^Then, recorded by the game, and to be told after the player's act: (.*)$/

  test "kept requests and held facts still match HEAD without buying calls" do
    captured = Eval::Prompt::Shout.capture
    assert_equal Eval::Prompt::Shout.identity(captured), kept.request_identity
    shared = Eval::Prompt::RequestVersion.offline(Eval::Prompt.corpus("shout"))
    assert_equal kept.request_identity, shared.fetch(:request_identity)
    assert_equal kept.prompt_digest, shared.fetch(:prompt_digest)
    assert_equal Eval::Prompt.digest(Eval::Prompt.corpus("shout")), kept.corpus_digest
    assert_equal Eval::Noise::MIN_RUNS, kept.reps
    assert_equal [ "mistralai/mistral-medium-3-5" ], kept.arms
    assert_equal kept.arms, kept.answered_by
    assert_equal captured.keys, kept.prompt_shapes.keys
    assert_equal Eval::Prompt.corpus("shout").size * kept.reps, kept.rows.size
    kept.rows.each do |row|
      designated = captured.fetch(row.fetch("shape"))
      assert_equal designated.fetch("request")[:user], row.fetch("prompt"), row.fetch("id")
      assert_equal Playthrough::PromptVersion.narration_instructions, row.fetch("instructions_digest")
      assert_equal 1, row.fetch("calls")
      assert_nil row["error"]
    end
  end

  test "a heard shout and a same-room act are told after the act, and a shout from too far is not told" do
    kept.rows.each do |row|
      stated = row.fetch("prompt")[THEN, 1]
      if row.fetch("shape") == "far"
        assert_nil stated, row.fetch("id")
        assert_not_includes row.fetch("prompt"), row.dig("facts", "shout", "fact"), row.fetch("id")
      else
        assert_equal row.dig("facts", "acts").join(" "), stated, row.fetch("id")
      end
    end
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
    paths = %w[lib/eval/prompt/shout.rb lib/eval/prompt/shout/stage.rb lib/eval/prompt/shout/bench.rb
               test/fixtures/files/prompt_shout_corpus.yml test/lib/eval/prompt/shout_kept_set_test.rb]
    paths += %w[prompt.json receipts.json README.md].map { |file| "db/eval/#{Eval::Prompt::Shout::BASELINE}/#{file}" }
    paths.each { |path| assert_includes Eval::MEASUREMENT_FILES, path }
  end

  private

  def directory = Eval.kept_root.join(Eval::Prompt::Shout::BASELINE)
  def kept = @kept ||= Eval::Prompt::Result.load(directory)
end
