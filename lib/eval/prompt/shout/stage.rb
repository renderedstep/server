# One shout, or one act in the player's room, held on a staged moment inside
# Classifier::Stage's rollback boundary. The person is the first in the room
# with a pursuit, as for speech. For a shout they are stood in another room
# of the game first (this game's own `npc_states` row, never the world's), and
# the row is the shout the engine offers them there with the player where the
# position stands, with the engine's own token and fact. `same_room` has them
# walk out of the player's room instead, as `Eval::Prompt::Seen` does, and its
# request is the seen corpus's, byte for byte.
class Eval::Prompt::Shout::Stage < Eval::Prompt::Speech::Stage
  SHAPES = %w[heard far same_room].freeze

  def prepare
    raise ArgumentError, "unknown shout shape #{kase.shape.inspect}" unless SHAPES.include?(kase.shape)

    @done = kase.shape == "same_room" ? walk_out! : shout!(kase.shape == "heard" ? next_room : far_room)
    game.reload
    self
  end

  def facts
    { "shout" => { "who" => speaker.fullname, "nickname" => speaker.nickname, "token" => @done.chosen,
                   "fact" => @done.fact, "from" => @done.location.name, "heard" => kase.shape != "far" },
      "acts" => game.volitions.untold.chronological.map(&:fact) }
  end

  private

  def here = game.current_location

  # The first room a way leads to from the player's.
  def next_room
    here.exits.order(:id).first or raise ArgumentError, "#{kase.id}: #{here.name} has no way out"
  end

  # A room two ways from the player's: every room of the staged world is next
  # to the office, so one is added past the next room, inside the stage's
  # rollback, with no way to or from the player's.
  def far_room
    beyond = next_room
    game.story.locations.create!(name: "The Back Stair", detail_level: "realized",
                                 description: "A narrow stair behind #{beyond.name}.",
                                 lore: "Nobody uses it.").tap do |far|
      LocationConnection.create!(location: beyond, connected_location: far, distance: "adjacent",
                                 travel_method: "walking", time_to_travel: 1)
      LocationConnection.create!(location: far, connected_location: beyond, distance: "adjacent",
                                 travel_method: "walking", time_to_travel: 1)
    end
  end

  def shout!(from)
    game.npc_states.find_or_create_by!(character: speaker).update!(location: from, following: false)
    shout = Playthrough::Requests.shout_choice(game.reload, speaker, location: from, party: here) or
      raise ArgumentError, "#{kase.id}: #{speaker.fullname} is offered no shout from #{from.name}"
    game.volitions.create!(character: speaker, location: from, chosen: shout.fetch("token"), status: "applied",
                           fact: shout.fetch("fact"), serves: "conscious", round: 1,
                           decided_by: Playthrough::Volition::DECIDED_BY_DIE)
  end

  def walk_out!
    volition = Playthrough::Volition.new(game, speaker, location: here)
    token = volition.choices.keys.find { |offered| offered.start_with?("move:") } or
      raise ArgumentError, "#{kase.id}: #{speaker.fullname} is offered no walk out of #{here.name}"
    volition.apply!(token)
    game.volitions.where(character: speaker).order(:id).last
  end
end
