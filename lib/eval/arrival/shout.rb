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
  # Bought on the engine that lets somebody left behind shout. There is no
  # before side: the engine before had no shout to stage, and the far case's
  # request is the seen corpus's `unseen` one byte for byte. Answered by
  # `Eval::Arrival::Budget::MODEL`; the set's `model` label is the arrival
  # study's, as every arrival set's is.
  BASELINE = Rails.root.join("db/eval/arrival-shout-after-2026-12-18")

  def self.cases = JSON.parse(CORPUS.read).fetch("cases")
  def self.model = Eval::Arrival.model
  def self.digest = Digest::SHA256.hexdigest(CORPUS.read)
  def self.stage = Stage

  def self.estimate(reps: Eval::Noise::MIN_RUNS) = Eval::Arrival.estimate(reps: reps, cases: cases)
end
