# The seen corpus's staged arrival, with Tobin Reyes shouting after the
# party instead of acting in the market: `shout` from the market itself, the
# room next to the counting house, and `shout_far` from the harbour wall, a
# room joined to the market and not to the counting house, where he is stood
# first (this game's own `npc_states` row). The row is the shout the engine
# offers him there with the party in the counting house
# (`Playthrough::Requests.shout_choice`), with its own token and fact.
class Eval::Arrival::Shout::Stage < Eval::Arrival::Seen::Stage
  # Who shouted from the room next door, whom the arrival should have heard,
  # and who shouted from too far, whom it should not name at all.
  def facts
    shouts = game.volitions.where(id: settled).order(:id).select { |row| row.chosen.start_with?("shout:") }
    heard, unheard = shouts.partition { |row| row.location_id == origin.id }
    super.merge("shouter" => heard.first&.character&.fullname, "unheard" => unheard.map { |row| row.character.fullname })
  end

  private

  def act!(act)
    from = case act
    when "shout" then origin
    when "shout_far" then far_room
    else raise ArgumentError, "#{kase.fetch('id')}: unknown shout #{act.inspect}"
    end
    game.npc_states.find_or_create_by!(character: mover).update!(location: from, following: false) unless from == origin
    shout = Playthrough::Requests.shout_choice(game.reload, mover, location: from, party: room) or
      raise ArgumentError, "#{kase.fetch('id')}: #{mover.fullname} is offered no shout from #{from.name}"
    game.volitions.create!(character: mover, location: from, chosen: shout.fetch("token"), status: "applied",
                           fact: shout.fetch("fact"), serves: "conscious", round: 1,
                           decided_by: Playthrough::Volition::DECIDED_BY_DIE).id
  end

  def far_room
    @far_room ||= story.locations.create!(id: -920004, name: "Harbour Wall", detail_level: "realized",
                                          description: "A wall above the water.", lore: "The harbour's old wall.").tap do |wall|
      LocationConnection.create!(location: origin, connected_location: wall, distance: "adjacent",
                                 travel_method: "walking", time_to_travel: 1)
      LocationConnection.create!(location: wall, connected_location: origin, distance: "adjacent",
                                 travel_method: "walking", time_to_travel: 1)
    end
  end
end
