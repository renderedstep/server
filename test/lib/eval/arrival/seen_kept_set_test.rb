require "test_helper"

# WHAT THE OTHERS DID AS THE PARTY WALKED IN, KEPT: the set the seen corpus
# was bought as, rebuilt offline. Every case's request is today's, with the row
# the other person's turn would have written held on the staged arrival.
class Eval::Arrival::SeenKeptSetTest < ActiveSupport::TestCase
  test "kept set covers every seen case at the minimum repetitions on one pinned model" do
    data = JSON.parse(Eval::Arrival::Seen::BASELINE.join(Eval::Arrival::RESULTS).read)
    assert_equal Eval::Arrival::Seen.digest, data.fetch("corpus_digest")
    assert_operator data.fetch("reps"), :>=, Eval::Noise::MIN_RUNS
    requests = Eval::Arrival::Seen.cases.to_h do |kase|
      [ kase.fetch("id"), Eval::Arrival::Seen::Stage.open(kase) { |stage| stage.request } ]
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
    %w[arrival-seen-walkin-2026-12-19 arrival-seen-walkin-before-2026-12-19
       arrival-seen-told-b-2026-12-19 arrival-seen-told-2026-12-19
       arrival-seen-after-2026-12-18 arrival-seen-before-2026-12-18].each do |set|
      assert_includes Eval::MEASUREMENT_FILES, "db/eval/#{set}/#{Eval::Arrival::RESULTS}"
    end
  end
end
