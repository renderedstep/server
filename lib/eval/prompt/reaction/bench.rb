# The branch bench's protocol over the reaction corpus: one pending moment a
# case, staged in a rolled-back transaction, and the narrator's reaction
# request the engine builds from it. Only what stages the moment differs.
class Eval::Prompt::Reaction::Bench < Eval::Prompt::Branches::Bench
  private

  def capture = Eval::Prompt::Reaction.capture(corpus)
  def identity(captured) = Eval::Prompt::Reaction.identity(captured)
  def stage(kase, game) = Eval::Prompt::Reaction::Stage.new(kase, game).prepare
end
