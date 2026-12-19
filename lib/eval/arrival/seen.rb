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
  # Bought on the engine that settles the turn first, and judged against
  # `arrival-seen-before-2026-12-18`, the same staged rows on the engine
  # before, whose arrival had no block for them. Both were answered by
  # `Eval::Arrival::Budget::MODEL`; the sets' `model` label is the arrival
  # study's, as every arrival set's is.
  BASELINE = Rails.root.join("db/eval/arrival-seen-after-2026-12-18")

  def self.cases = JSON.parse(CORPUS.read).fetch("cases")
  def self.model = Eval::Arrival.model
  def self.digest = Digest::SHA256.hexdigest(CORPUS.read)
  def self.stage = Stage

  def self.estimate(reps: Eval::Noise::MIN_RUNS) = Eval::Arrival.estimate(reps: reps, cases: cases)
end
