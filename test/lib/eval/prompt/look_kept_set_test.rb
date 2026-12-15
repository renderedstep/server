require "test_helper"

# A look around the room, or at somebody in it, with people there: the kept
# set is held to today's corpus and to the look requests the engine builds for
# it, without buying a call.
class Eval::Prompt::LookKeptSetTest < ActiveSupport::TestCase
  LOOKS = "How each of them looks:".freeze

  test "kept requests still match HEAD without buying calls" do
    shared = Eval::Prompt::RequestVersion.offline(corpus)
    assert_equal kept.request_identity, shared.fetch(:request_identity)
    assert_equal kept.prompt_digest, shared.fetch(:prompt_digest)
    assert_equal Eval::Prompt.digest(corpus), kept.corpus_digest
    assert_equal Eval::Noise::MIN_RUNS, kept.reps
    assert_equal [ "mistralai/mistral-medium-3-5" ], kept.arms
    assert_equal kept.arms, kept.answered_by
    assert_equal corpus.size * kept.reps, kept.rows.size
    kept.rows.each do |row|
      assert_includes row.fetch("prompt"), "\n\n#{LOOKS}\n", row.fetch("id")
      assert_includes row.fetch("prompt"), "The player is looking around, or at someone here.", row.fetch("id")
      assert_equal 1, row.fetch("calls")
      assert_nil row["error"]
    end
  end

  test "the before side sent the examine line and no looks on the same corpus" do
    before = Eval::Prompt::Result.load(Eval.kept_root.join("#{Eval::Prompt::LOOK_BASELINE}-before"))
    assert_equal kept.corpus_digest, before.corpus_digest
    assert_not_equal kept.request_identity, before.request_identity
    before.rows.each do |row|
      assert_not_includes row.fetch("prompt"), LOOKS
      assert_includes row.fetch("prompt"), "The player is looking more closely at something that is here."
    end
  end

  test "measured calls have token receipts inside the authorization" do
    receipts = JSON.parse(directory.join("receipts.json").read)
    input = kept.rows.sum { |row| row.fetch("input_tokens") }
    output = kept.rows.sum { |row| row.fetch("output_tokens") }
    assert_equal kept.rows.size, receipts.fetch("calls")
    assert_equal input, receipts.fetch("input_tokens")
    assert_equal output, receipts.fetch("output_tokens")
    actual = (input * receipts.fetch("input_per_million") + output * receipts.fetch("output_per_million")) / 1_000_000.0
    assert_in_delta actual, receipts.fetch("actual_usd"), 1e-12
    assert_operator actual, :<=, receipts.fetch("authorized_usd")
  end

  test "the manifest includes the corpus and the kept evidence" do
    paths = %w[test/fixtures/files/prompt_look_corpus.yml test/lib/eval/prompt/look_kept_set_test.rb]
    paths += %w[prompt.json receipts.json README.md].map { |file| "db/eval/#{Eval::Prompt::LOOK_BASELINE}/#{file}" }
    paths.each { |path| assert_includes Eval::MEASUREMENT_FILES, path }
  end

  test "the corpus validates" do
    assert_empty corpus.problems
  end

  private

  def corpus = Eval::Prompt.corpus("look")
  def directory = Eval.kept_root.join(Eval::Prompt::LOOK_BASELINE)
  def kept = @kept ||= Eval::Prompt::Result.load(directory)
end
