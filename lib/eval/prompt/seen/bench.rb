# The branch bench's protocol over the seen corpus: one pending moment a case,
# staged in a rolled-back transaction, and the narrator's request the engine
# builds from it. Only what stages the moment differs.
class Eval::Prompt::Seen::Bench < Eval::Prompt::Branches::Bench
  private

  def capture = Eval::Prompt::Seen.capture(corpus)
  def identity(captured) = Eval::Prompt::Seen.identity(captured)
  def stage(kase, game) = Eval::Prompt::Seen::Stage.new(kase, game).prepare
end
