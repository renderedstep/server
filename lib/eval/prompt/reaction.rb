# WHAT SOMEBODY DID BESIDE THE PLAYER'S OWN PUT ON OR TAKE OFF, TOLD BY THE
# NARRATOR: the reaction corpus's cases.
#
# A put on, a take off, a pick up and a put down are told in the game's own
# line, and the narrator is asked only when somebody else did a thing the game
# recorded on that turn -- and then asked to tell only that (the engine's
# `narration::reaction_call`, `scene/narrator.yml`'s `reaction`). That is the
# turn the owner's "You already wear Ida's coat" came from: his mother spoke up
# unasked and asked for the coat he had just put on.
#
# NOT THE MAIN CORPUS, which plays a turn on a fixed reading: there the engine
# narrates the act itself, as it did before the game told these acts, so the
# reaction ask is never sent. A PENDING MOMENT, AS SPEECH IS
# (`Eval::Prompt::Speech`): the stage writes the rows the act and the speech
# die would have written, and the narrator's request is the engine's reaction
# request built from them. Its own file, so no other corpus loses its kept set.
module Eval::Prompt::Reaction
  # Bought with the narrator's fidelity wording, and judged against
  # `prompt-reaction-2026-12-14-fidelity-before` bought the same day.
  BASELINE = "prompt-reaction-2026-12-14-fidelity".freeze

  def self.capture(corpus = Eval::Prompt.corpus("reaction"))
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
