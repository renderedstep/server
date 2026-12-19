# SOMEBODY LEFT BEHIND SHOUTING AFTER THE PARTY TO COME BACK, TOLD BY THE
# ARRIVAL WHERE THE PLAYER HEARS IT: the shout corpus's cases.
#
# The engine settles what the people the party walks away from do on the
# turn it walks, counting the party as already in the room it walks into,
# and one thing they may do is shout after it ("<who> shouted from <room> to
# <player> in <room> to come back. Nobody moved."). Who hears it is the
# engine's: from the room next door through an open way it is told in the
# arrival's "## After You Come In" block; from farther it is told nowhere.
#
# THE SEEN CORPUS'S STAGED ARRIVAL (`Eval::Arrival::Seen::Stage`), with the
# row held being the shout the engine offers Tobin Reyes (`Stage`), with its
# own token and fact. Its own corpus file and its own set, so no other
# arrival set moves.
module Eval::Arrival::Shout
  CORPUS = Rails.root.join("test/fixtures/files/arrival_shout_corpus.json")
  # Bought on the engine whose rule on who is here names the block as its one
  # exception and whose block asks for each line in the summary too, and
  # judged against `arrival-shout-after-2026-12-18`, the engine that first let
  # somebody left behind shout (which had no before side: the engine before
  # it had no shout to stage). `arrival-shout-told-2026-12-19` is the
  # exception sentence alone. The far case's request is the seen corpus's
  # `unseen` one byte for byte. Answered by `Eval::Arrival::Budget::MODEL`;
  # the sets' `model` label is the arrival study's, as every arrival set's is.
  BASELINE = Rails.root.join("db/eval/arrival-shout-told-b-2026-12-19")

  def self.cases = JSON.parse(CORPUS.read).fetch("cases")
  def self.model = Eval::Arrival.model
  def self.digest = Digest::SHA256.hexdigest(CORPUS.read)
  def self.stage = Stage

  def self.estimate(reps: Eval::Noise::MIN_RUNS) = Eval::Arrival.estimate(reps: reps, cases: cases)
end
