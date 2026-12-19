# The arrival bench's staged arrival, with Tobin Reyes standing in the market
# the party leaves and one act of his held on it inside the same rollback: the
# first act of the case's shape `Playthrough::Volition` offers him there,
# applied by it, so its row and fact are the ones his turn would have written.
# The arrival request names that row as settled on the same turn, as the
# engine's own move does.
class Eval::Arrival::Seen::Stage < Eval::Arrival::Stage
  attr_reader :settled, :mover

  def build!
    super
    @mover = person(920003, "Tobin Reyes", "Tobin")
    mover.update!(location: origin, desire_pursuit: "attend")
    Item.create!(playthrough: game, location: origin, name: "tin lantern", description: "A tin lantern.", properties: "{}")
    @settled = kase.fetch("acts").map { |act| act!(act) }
    game.reload
    @generator = Scene::Generator.new(room, previous_scene: @previous, playthrough: game)
  end

  # THE ARRIVAL REQUEST THE ENGINE BUILDS, naming the rows held as settled on
  # the turn the party walked in.
  def request
    Playthrough::Requests.build(:arrival, playthrough: game.id, location: room.id, previous_scene: @previous.id,
                                          opening: false, settled: settled)
  end

  # Who walked in after the party, what was taken out of their sight, and who
  # the player left here and is not here now, for the scorer to look for and
  # not to look for.
  def facts
    rows = game.volitions.where(id: settled).order(:id)
    follower = rows.find { |row| row.chosen == "move:#{room.id}" }&.character&.fullname
    super.merge("settled" => rows.map { |row| { "who" => row.character.fullname, "chosen" => row.chosen.sub(/:-?\d+\z/, ""),
                                                 "status" => row.status, "fact" => row.fact } },
                "follower" => follower,
                "stayed_behind" => kase["left"] == "with_tobin" && follower.nil? ? mover.fullname : nil,
                "unseen" => rows.select { |row| row.chosen.start_with?("take:") }
                                .map { |row| game.items.find(row.chosen.split(":").last).name })
  end

  private

  def act!(act)
    volition = Playthrough::Volition.new(game.reload, mover, location: origin)
    token = volition.choices.keys.find { |offered| offered == act || offered.start_with?("#{act}:") } or
      raise ArgumentError, "#{kase.fetch('id')}: #{mover.fullname} is offered no #{act.inspect} in #{origin.name}"
    volition.apply!(token)
    game.volitions.where(character: mover).order(:id).last.id
  end
end
