# A put on or a take off already applied, and the first person in the room
# with a pursuit asking for the very thing, inside Classifier::Stage's
# rollback boundary. The act's line is the engine's own
# (`Playthrough::Requests.own_act_words`), the speech is held with the
# engine's fact (`Eval::HeldSpeech`), and the request is the engine's
# reaction request over those rows.
class Eval::Prompt::Reaction::Stage < Eval::Prompt::Speech::Stage
  # What each shape does with the thing: the act, and whether it ends worn.
  ACTS = { "wear_asked" => [ :wear, true ], "remove_asked" => [ :remove, false ] }.freeze
  # Which way the thing went, as the moment marks it.
  DIRECTIONS = { wear: :worn, remove: :removed }.freeze

  def prepare
    act, worn = ACTS.fetch(kase.shape) { raise ArgumentError, "unknown reaction shape #{kase.shape.inspect}" }
    @act = act
    thing.update!(worn: worn)
    @line = Playthrough::Requests.own_act_words(thing, act: act)
    @said = Eval::HeldSpeech.say!(game, speaker, "ask:#{thing.id}")
    game.reload
    self
  end

  # THE NARRATOR'S REQUEST FOR THE STAGED MOMENT, the engine's reaction ask:
  # `{system, user}`. The thing is marked as moved on this turn where the
  # engine marks a put on or a take off; an engine that marks only a pick up
  # and a put down (before the narrator-fidelity change) refuses the mark,
  # and its own turn sends the ask with none, so that is what is asked here.
  def request
    @request ||= begin
      Playthrough::Requests.reaction(game, act: @line, handled: { item: thing, direction: DIRECTIONS.fetch(@act) })
    rescue Playthrough::Requests::Unbuilt => error
      raise unless error.message.include?("taken or dropped")

      Playthrough::Requests.reaction(game, act: @line)
    end or raise ArgumentError, "#{kase.id}: nothing else was recorded, so no narrator would be asked"
  end

  def facts = super.merge("act" => { "kind" => @act.to_s, "item" => thing.name, "line" => @line })

  private

  # The thing the act moves, in the party's own hands: for a put on, the
  # first thing held that has a place on the body and is not worn; for a
  # take off, the first thing worn. Chosen from the records rather than named
  # in the corpus, because a target on a case is read against the closed set
  # of a played act, and nothing is played here.
  def thing
    @thing ||= begin
      held = game.carried.where.not(wear: nil)
      (@act == :wear ? held.where(worn: false) : held.where(worn: true)).first or
        raise ArgumentError, "#{kase.id}: the party holds nothing to #{@act} at #{game.current_location.name}"
    end
  end
end
