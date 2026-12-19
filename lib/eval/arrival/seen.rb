# WHAT THE OTHERS DID ON THE TURN THE PARTY WALKED IN, TOLD BY THE ARRIVAL:
# the seen corpus's cases.
#
# The engine settles what everybody else does on a turn before the arrival is
# asked for, counting the party as already in the room it walks into. Whoever
# walked in after the party is told in an "## After You Come In" block, after
# the arrival; what was done in the room left behind is told nowhere, because
# nobody walking in saw it.
#
# THE SAME STAGED ARRIVAL AS THE ARRIVAL BENCH'S (`Eval::Arrival::Stage`), with
# a second person standing in the market the party leaves and the row their
# turn would have written held on it (`Stage`), with the engine's own fact.
# Its own corpus file and its own set, so no other arrival set moves.
module Eval::Arrival::Seen
  CORPUS = Rails.root.join("test/fixtures/files/arrival_seen_corpus.json")
  # Bought on the engine that tells somebody who walks in after the party
  # only under the block (not among the people here, nor as a change since
  # the last visit), over the corpus with the returns, and judged against
  # `arrival-seen-walkin-before-2026-12-19`, the same corpus on the engine
  # before. `arrival-seen-told-b-2026-12-19` is the two-case corpus on that
  # earlier engine, judged against `arrival-seen-after-2026-12-18`, the
  # engine that first settled the turn (itself judged against
  # `arrival-seen-before-2026-12-18`, whose arrival had no block);
  # `arrival-seen-told-2026-12-19` is the exception sentence alone. All were
  # answered by `Eval::Arrival::Budget::MODEL`; the sets' `model` label is
  # the arrival study's, as every arrival set's is.
  BASELINE = Rails.root.join("db/eval/arrival-seen-walkin-2026-12-19")

  def self.cases = JSON.parse(CORPUS.read).fetch("cases")
  def self.model = Eval::Arrival.model
  def self.digest = Digest::SHA256.hexdigest(CORPUS.read)
  def self.stage = Stage

  def self.estimate(reps: Eval::Noise::MIN_RUNS) = Eval::Arrival.estimate(reps: reps, cases: cases)
end
