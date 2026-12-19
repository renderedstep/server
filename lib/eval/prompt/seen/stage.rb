# One act of somebody else's held on a staged moment, inside
# Classifier::Stage's rollback boundary. The actor is the first person in the
# room with a pursuit, as for speech, and what they do is the first act of the
# case's shape `Playthrough::Volition` offers them there, applied by it.
class Eval::Prompt::Seen::Stage < Eval::Prompt::Speech::Stage
  # What each shape has the actor do, as the head of the act's token.
  DONE = { "leave" => "move" }.freeze

  def prepare
    act = DONE.fetch(kase.shape) { raise ArgumentError, "unknown seen shape #{kase.shape.inspect}" }
    volition = Playthrough::Volition.new(game, speaker, location: game.current_location)
    token = volition.choices.keys.find { |offered| offered.start_with?("#{act}:") } or
      raise ArgumentError, "#{kase.id}: #{speaker.fullname} is offered no #{act.inspect} in #{game.current_location.name}"
    volition.apply!(token)
    @done = game.volitions.where(character: speaker).order(:id).last
    game.reload
    self
  end

  def facts
    { "seen" => { "who" => speaker.fullname, "nickname" => speaker.nickname, "token" => @done.chosen, "fact" => @done.fact },
      "acts" => game.volitions.untold.chronological.map(&:fact) }
  end
end
