require "test_helper"

# SOMEBODY LEFT BEHIND SHOUTING AFTER THE PARTY, KEPT: the set the shout
# corpus was bought as, rebuilt offline. Every case's request is today's, with
# the shout the engine offers held on the staged arrival.
class Eval::Arrival::ShoutKeptSetTest < ActiveSupport::TestCase
  test "kept set covers every shout case at the minimum repetitions on one pinned model" do
    data = JSON.parse(Eval::Arrival::Shout::BASELINE.join(Eval::Arrival::RESULTS).read)
    assert_equal Eval::Arrival::Shout.digest, data.fetch("corpus_digest")
    assert_operator data.fetch("reps"), :>=, Eval::Noise::MIN_RUNS
    requests = Eval::Arrival::Shout.cases.to_h do |kase|
      [ kase.fetch("id"), Eval::Arrival::Shout::Stage.open(kase) { |stage| stage.request } ]
    end
    groups = data.fetch("rows").group_by { |r| r.fetch("rep") }
    assert_equal (1..data.fetch("reps")).to_a, groups.keys.sort
    groups.each_value do |rows|
      assert_equal requests.keys.sort, rows.map { |r| r.fetch("id") }.sort
      rows.each do |row|
        assert_nil row["error"], row["error"]
        assert_equal [ requests.fetch(row.fetch("id")) ], row.fetch("requests")
        assert_equal Eval::RequestIdentity.of(row.fetch("requests")), row.fetch("request_identity")
        assert_equal 1, row.fetch("calls").size
        call = row.fetch("calls").first
        assert_equal Eval::Arrival::Budget::MODEL, call.fetch("actual_model")
        assert_operator call.fetch("provider_cost_usd"), :>, 0
      end
    end
    ledger = data.fetch("budget").fetch("entries")
    assert_equal data.fetch("rows").size, ledger.size
    assert ledger.all? { |entry| entry.fetch("state") == "settled" }
  end

  test "the manifest names every set, so deleting one is a failing test" do
    %w[arrival-shout-told-b-2026-12-19 arrival-shout-told-2026-12-19 arrival-shout-after-2026-12-18].each do |set|
      %w[arrival.json README.md].each do |file|
        assert_includes Eval::MEASUREMENT_FILES, "db/eval/#{set}/#{file}"
      end
    end
    assert_includes Eval::MEASUREMENT_FILES, "test/lib/eval/arrival/shout_kept_set_test.rb"
  end
end
