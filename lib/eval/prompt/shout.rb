# SOMEBODY IN ANOTHER ROOM SHOUTING TO THE PLAYER TO COME BACK, TOLD BY THE
# NARRATOR WHERE THE PLAYER HEARS IT: the shout corpus's cases.
#
# Somebody the player has walked away from may shout after them, as their act
# on the line ("<who> shouted from <room> to <player> in <room> to come back.
# Nobody moved."). Who hears it is the engine's, from the way between the two
# rooms: from the next room through an open way the player hears it, and it is
# told after the typed line ("Then, recorded by the game, and to be told after
# the player's act: ..."); from farther it is told nowhere. Three cases: a
# shout heard from the next room, one from too far, and an act in the
# player's own room, which tells as it did before shouting existed.
#
# A PENDING MOMENT, AS SPEECH IS (`Eval::Prompt::Speech`): the stage writes the
# row the person's turn would have written, with the engine's own token and
# fact (`Playthrough::Requests.shout_choice`), and the narrator's request is
# the engine's, built from the rows. Its own file, so no other corpus loses
# its kept set.
module Eval::Prompt::Shout
  # Bought on the engine that lets somebody left behind shout. There is no
  # before side: the engine before had no shout to stage.
  BASELINE = "prompt-shout-2026-12-18".freeze

  def self.capture(corpus = Eval::Prompt.corpus("shout"))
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
