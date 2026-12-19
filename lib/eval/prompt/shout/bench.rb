# The branch bench's protocol over the shout corpus: one pending moment a
# case, staged in a rolled-back transaction, and the narrator's request the
# engine builds from it. Only what stages the moment differs.
class Eval::Prompt::Shout::Bench < Eval::Prompt::Branches::Bench
  private

  def capture = Eval::Prompt::Shout.capture(corpus)
  def identity(captured) = Eval::Prompt::Shout.identity(captured)
  def stage(kase, game) = Eval::Prompt::Shout::Stage.new(kase, game).prepare
end
