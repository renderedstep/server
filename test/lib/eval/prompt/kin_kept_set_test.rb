require "test_helper"

# Somebody the player calls something: the kept set is held to today's corpus
# and to the requests the engine builds for it, without buying a call.
class Eval::Prompt::KinKeptSetTest < ActiveSupport::TestCase
  CALLED = 'The player calls Halkett Rowe "uncle": name him "your uncle" in the telling, ' \
           '"Uncle" when the player speaks to him.'.freeze
  OTHERS = "Anyone else keeps their own name.".freeze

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
      assert_equal 1, row.fetch("calls")
      assert_nil row["error"]
    end
  end

  test "only a case where the player calls Rowe something says so, right after who is here" do
    kept.rows.each do |row|
      prompt = row.fetch("prompt")
      if row.fetch("position") == "office-uncle"
        assert_includes prompt, "Nobody else is present.\n\n#{CALLED}\n#{OTHERS}\n\n", row.fetch("id")
      else
        assert_not_includes prompt, "The player calls", row.fetch("id")
      end
    end
  end

  test "the narrator said your uncle wherever it was asked to, and the before side never did" do
    asked, plain = kept.rows.partition { |row| row.fetch("position") == "office-uncle" }
    asked.each { |row| assert_match(/\byour uncle\b/i, row.fetch("text"), row.fetch("id")) }
    plain.each { |row| assert_no_match(/\buncle\b/i, row.fetch("text"), row.fetch("id")) }

    before = Eval::Prompt::Result.load(Eval.kept_root.join("#{Eval::Prompt::KIN_BASELINE}-before"))
    assert_equal kept.corpus_digest, before.corpus_digest
    assert_not_equal kept.request_identity, before.request_identity
    before.rows.each do |row|
      assert_not_includes row.fetch("prompt"), "The player calls"
      assert_no_match(/\buncle\b/i, row.fetch("text"), row.fetch("id"))
    end
  end

  test "measured calls have token receipts inside the authorization" do
    [ directory, Eval.kept_root.join("#{Eval::Prompt::KIN_BASELINE}-before") ].each do |set|
      result = Eval::Prompt::Result.load(set)
      receipts = JSON.parse(set.join("receipts.json").read)
      input = result.rows.sum { |row| row.fetch("input_tokens") }
      output = result.rows.sum { |row| row.fetch("output_tokens") }
      assert_equal result.rows.size, receipts.fetch("calls")
      assert_equal input, receipts.fetch("input_tokens")
      assert_equal output, receipts.fetch("output_tokens")
      actual = (input * receipts.fetch("input_per_million") + output * receipts.fetch("output_per_million")) / 1_000_000.0
      assert_in_delta actual, receipts.fetch("actual_usd"), 1e-12
      assert_operator actual, :<=, receipts.fetch("authorized_usd")
    end
  end

  test "the manifest includes the corpus and the kept evidence" do
    paths = %w[test/fixtures/files/prompt_kin_corpus.yml test/lib/eval/prompt/kin_kept_set_test.rb]
    paths += %w[prompt.json receipts.json README.md].map { |file| "db/eval/#{Eval::Prompt::KIN_BASELINE}/#{file}" }
    paths += %w[prompt.json receipts.json].map { |file| "db/eval/#{Eval::Prompt::KIN_BASELINE}-before/#{file}" }
    paths.each { |path| assert_includes Eval::MEASUREMENT_FILES, path }
  end

  test "the corpus validates" do
    assert_empty corpus.problems
  end

  private

  def corpus = Eval::Prompt.corpus("kin")
  def directory = Eval.kept_root.join(Eval::Prompt::KIN_BASELINE)
  def kept = @kept ||= Eval::Prompt::Result.load(directory)
end
