# WHAT SOMEBODY ELSE DID ON THE PLAYER'S OWN TURN, TOLD BY THE NARRATOR AFTER
# THE PLAYER'S ACT: the seen corpus's cases.
#
# The engine settles what everybody else does on a turn before the narrator is
# asked for the paragraph, and tells it what the player saw them do in a line
# after the typed one: "Then, recorded by the game, and to be told after the
# player's act: ...". Somebody who walked out on that turn is already gone from
# who is here. What this measures is whether the prose tells the act after the
# player's own, and does not keep the person in the room.
#
# A PENDING MOMENT, AS SPEECH IS (`Eval::Prompt::Speech`): the stage writes the
# row the person's turn would have written, with `Playthrough::Volition`'s own
# fact, and the narrator's request is the engine's, built from the rows. Its
# own file, so no other corpus loses its kept set.
module Eval::Prompt::Seen
  # Bought on the engine that settles the turn first, and judged against
  # `prompt-seen-2026-12-18-before`, the same staged row on the engine before.
  BASELINE = "prompt-seen-2026-12-18".freeze

  def self.capture(corpus = Eval::Prompt.corpus("seen"))
    corpus.cases.sort_by(&:id).group_by(&:shape).transform_values do |cases|
      kase = cases.first
      Eval::Classifier::Stage.open([ corpus.position(kase.position) ],
                                   label: Eval::Prompt::Corpus::STAGE_LABEL, retitle: true,
                                   roots: Eval::Prompt::WORLD_ROOTS, pinned: true) do |stages|
        stage = Stage.new(kase, stages.fetch(kase.position).playthrough).prepare
        { "request" => Eval::RequestIdentity.request(stage.request.fetch("system"), stage.prompt, nil),
          "facts" => stage.facts }
      end
    end.sort.to_h
  end

  def self.identity(capture = self.capture)
    Eval::RequestIdentity.of(capture.transform_values { |row| row.fetch("request") })
  end
end
