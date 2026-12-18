require "test_helper"

# Maren, whom Cal calls "mother", asked what is for breakfast: every request the
# kept set sent is what today's engine builds from the stored answers, and the
# exchange narrator was asked for "your mother" only where Cal calls her that.
class Eval::Dialogue::KinKeptSetTest < ActiveSupport::TestCase
  def kept = Eval::Dialogue::Result.load(Eval.kept_root.join(Eval::Dialogue::KIN_BASELINE))

  test "the set contains every repetition of the kin corpus on the approved model" do
    result = kept
    result.validate_complete!
    assert_equal "kin", result.data.fetch("corpus")
    assert_equal Eval::Dialogue.digest("kin"), result.data.fetch("corpus_digest")
    assert_equal Eval::Dialogue.cases("kin").size * result.data.fetch("reps"), result.rows.size
    assert_operator result.data.fetch("reps"), :>=, Eval::Noise::MIN_RUNS
    result.rows.each do |row|
      assert_equal 2, row.fetch("calls").size
      row.fetch("calls").each { |call| assert_equal Eval::Dialogue::Budget::MODEL, call.fetch("actual_model") }
    end
  end

  test "the narrator was asked for your mother only where Cal calls her that, and wrote it" do
    called_by_case = Eval::Dialogue.cases("kin").to_h { |kase| [ kase.fetch("id"), Array(kase["called"]).any? ] }
    assert_equal [ false, true ], called_by_case.values.uniq.sort_by { |called| called ? 1 : 0 }
    kept.rows.each do |row|
      called = called_by_case.fetch(row.fetch("id"))
      narrator = row.fetch("requests").last.fetch("user")
      if called
        assert_includes narrator, 'The player calls Maren "mother": name her "your mother" in the telling, ' \
                                  '"Mother" when the player speaks to her.'
        assert_includes narrator, "Refer to the character as your mother."
        assert_match(/\byour mother\b/i, row.fetch("narration").to_s, row.fetch("id"))
      else
        assert_not_includes narrator, "The player calls"
        assert_no_match(/\bmother\b/i, row.fetch("narration").to_s, row.fetch("id"))
      end
    end
  end

  test "every emitted request matches today's builders" do
    kept.rows.each do |row|
      assert_equal Eval::Dialogue::Version.digest(row.fetch("requests")), row.fetch("request_digest")
      rebuilt = Eval::Dialogue::Version.rebuild(row)
      assert_equal row.fetch("requests"), rebuilt.fetch("requests"), "#{row.fetch('id')}:#{row.fetch('rep')} changed"
    end
  end

  test "the manifest includes the corpus and the kept evidence" do
    paths = %w[test/fixtures/files/dialogue_kin_corpus.json test/lib/eval/dialogue/kin_kept_set_test.rb]
    paths += %w[dialogue.json README.md].map { |file| "db/eval/#{Eval::Dialogue::KIN_BASELINE}/#{file}" }
    paths.each { |path| assert_includes Eval::MEASUREMENT_FILES, path }
  end
end
