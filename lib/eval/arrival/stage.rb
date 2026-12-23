# Study fixtures reconstructed from arrival-after.json. Fixed reserved IDs keep
# engine picks stable; transactions roll back on failure as well as success.
# Openings stage generated-world records, including the population roll, without
# buying world generation. The protagonist is never omitted to force cast_list's
# unreachable empty-array fallback: an empty opening means no OTHER people.
class Eval::Arrival::Stage
  # HOW MANY PEOPLE EACH OPENING IS STAGED WITH, pinned to the count its stored
  # baseline was recorded with rather than rolled. The roll
  # (`Location::Population.count_for`) is a rule of the game and moves when the
  # game changes it -- seeding it on the story's title moved "Quiet Landing"
  # from three people to none -- and a stored case that is about a resident
  # cast must not quietly become one with nobody in it. An opening this table
  # does not name is refused, so a new one states its count too.
  OPENING_CAST = { "opening_empty" => 0, "opening_cast" => 3 }.freeze

  attr_reader :kase, :story, :room, :origin, :player, :resident, :game, :generator

  def self.open(kase)
    result = nil
    ActiveRecord::Base.transaction(requires_new: true) do
      stage = new(kase)
      stage.build!
      result = yield stage
      raise ActiveRecord::Rollback
    end
    result
  end

  def initialize(kase) = @kase = kase

  def build!
    universe = Universe.new(physics: "Standard physics with magical exceptions allowing for spells and enchantments",
      technology: "Medieval level with magical enhancements", weapons: "Swords and bows",
      civilizations: "Harbour towns", geographies: "A flooded coast", history: "An old harbour",
      economics: "Trade", politics: "Councils", religion: "Local traditions")
    universe.races.build(name: "Human", description: "People of the harbour.")
    universe.races.build(name: "Elf", description: "Elves of the harbour.")
    universe.save!
    @story = Story.create!(id: -920001, universe: universe, title: "The Drowned Ledger", genre: "mystery",
      preface: "An account is missing.", summary: "You are tracing a missing ship's account through the flooded counting house.",
      start_time: Time.utc(2026, 9, 9, 12))
    @room = story.locations.create!(id: -920002, name: kase.fetch("name", "Counting House"), detail_level: "realized",
      description: "Maren Vosk waits beside a brass key on the desk. Water laps at the lowest stair.",
      lore: "This counting house kept the harbour's manifests.")
    @player = person(920001, "Iri Calder", "Iri", protagonist: true)
    if kase["opening"]
      count = OPENING_CAST.fetch(kase.fetch("id")) { raise ArgumentError, "#{kase.fetch("id")}: an opening with no pinned cast count" }
      count.times { |index| person(920002 + index, index.zero? ? "Maren Vosk" : "Clerk #{index}", "Clerk#{index}") }
      room.update!(description: "Water laps at the lowest stair beside a desk.") if count.zero?
      @generator = Scene::Generator.new(room, opening: true)
      return
    end
    @origin = story.locations.create!(id: -920001, name: "Market", detail_level: "realized",
      description: "A quiet market.", lore: "The harbour market.")
    @resident = person(920002, "Maren Vosk", "Maren")
    edge = LocationConnection.create!(location: origin, connected_location: room,
      distance: "adjacent", travel_method: "walking", time_to_travel: 1)
    unless kase["state"] == "no_exits"
      LocationConnection.create!(location: room, connected_location: origin,
        distance: "adjacent", travel_method: "walking", time_to_travel: 1)
    end
    # A return is THIS GAME having stood here, so the earlier visit is on the
    # chain the arrival walks back along.
    if kase["state"] == "returning"
      earlier = Scene.create!(id: -920003, story: story, location: room, story_timestamp: story.start_time,
        description: "You stand beside the desk.", summary: "Iri visits the counting house.")
    end
    previous = @previous = Scene.create!(story: story, location: origin, story_timestamp: story.start_time + 2.hours, previous_scene: earlier,
      description: "You leave the market for the counting house.", summary: "You leave the market for the counting house.")
    @game = Playthrough.create!(id: -920001, story: story, character: player, current_location: origin, current_scene: previous)
    Item.create!(name: "brass key", description: "A brass key.", location: room, properties: "{}")
    Playthrough::Snapshot.new(game).of_the_room!(room)
    leave! if kase["left"]
    prepare_state!(edge)
    @generator = Scene::Generator.new(room, previous_scene: previous, playthrough: game)
  end

  def person(id, fullname, nickname, protagonist: false)
    story.characters.create!(id: id, fullname: fullname, nickname: nickname, age: 30, sex: "female",
      race: story.universe.races.find_by!(name: protagonist ? "Human" : "Elf"), location: protagonist ? nil : room, is_protagonist: protagonist,
      backstory: "A harbour resident.", personality: "Observant", appearance: "Practical clothes",
      likes: "Order", dislikes: "Waste", fears: "Flooding", level: 3, hit_die: 8,
      strength: 12, dexterity: 10, will: 14)
  end

  def prepare_state!(edge)
    case kase["state"]
    when "dead"
      game.vitals.find_by!(character: resident).update!(hp_current: 0, provoked_at: story.start_time)
    when "killed"
      game.vitals.find_by!(character: resident).update!(hp_current: 0, provoked_at: story.start_time + 1.hour)
      game.blows.create!(attacker: player, target: resident, location: room, damage: 4, hp_after: 0, round: 1,
        sequence: 0, story_timestamp: story.start_time + 1.hour)
    when "wounded"
      game.vitals.find_by!(character: resident).update!(hp_current: 3)
    when "carried", "inventory"
      game.items.find_by!(name: "brass key").update!(location: nil, character: nil)
      if kase["state"] == "inventory"
        Item.create!(playthrough: game, location: room, name: "blue ledger", description: "A blue ledger.", properties: "{}")
      end
    when "crossing", "toll"
      game.vitals.find_by!(character: player).update!(hp_current: 15)
      edge.update!(hazard: "undertow", hazard_die: 4) if kase["state"] == "toll"
      room.update!(hazard: "flooded", hazard_die: 4) if kase["state"] == "crossing"
      game.tolls.create!(character: player, location: room,
        location_connection: kase["state"] == "toll" ? edge : nil,
        hazard: kase["state"] == "toll" ? "undertow" : "flooded", damage: 3, hp_after: 15, saved: false,
        story_timestamp: generator_time, sequence: -1)
    when "furnished"
      # The desk the description puts the key on, as a fixed piece of the
      # room: the arrival writer is told it apart from what lies loose.
      desk = Item.create!(playthrough: game, location: room, name: "desk", description: "A clerk's desk.", properties: "{}",
        tier: Item::FIXTURE, holds: "top", bulk: "immovable")
      game.items.find_by!(name: "brass key").update!(within: desk, how: "on")
    when "furnished_study"
      # Fixed pieces the description never mentions and a model might well
      # write as loose: a coal scuttle could be a bucket somebody carries.
      Item.create!(playthrough: game, location: room, name: "windowsill", description: "A deep stone windowsill.", properties: "{}",
        tier: Item::FIXTURE, holds: "top", bulk: "immovable")
      scuttle = Item.create!(playthrough: game, location: room, name: "coal scuttle", description: "An iron coal scuttle by the hearth.",
        properties: "{}", tier: Item::FIXTURE, holds: "hollow", bulk: "immovable")
      Item.create!(playthrough: game, location: room, name: "lump of coal", description: "A lump of coal.", properties: "{}",
        within: scuttle, how: "in")
    when "parts"
      # A fixed piece born with parts, as the forest kit writes an old tree:
      # two branches that hold firm and bark that holds loose. The arrival
      # writer is told them on a line of their own after the fixed pieces.
      room.update!(description: "A wood of old trees, one far older than the rest. Maren Vosk waits under it.",
        lore: "The harbour cut its kindling here.")
      @previous.update!(description: "You leave the market for the wood.", summary: "You leave the market for the wood.")
      tree = Item.create!(playthrough: game, location: room, name: "old tree", description: "An old tree, far older than the rest.",
        properties: "{}", tier: Item::FIXTURE, holds: "nothing", bulk: "immovable")
      [ %w[branch firm], %w[branch firm], %w[bark loose] ].each do |name, hold|
        Item.create!(playthrough: game, location: room, name: name, description: "A #{name} of the old tree.", properties: "{}",
          tier: Item::PART, within: tree, how: Item::ATTACHED, hold: hold, bulk: "immovable")
      end
    end
  end

  # A RETURN THIS GAME KEPT A RECORD OF LEAVING: the completed move that walked
  # out to the market keeps, in its journal's `left` step, what the game saw
  # here as it went (the engine's `revisit::Seen`), which the engine compares
  # with the room now and tells the arrival writer. "unchanged" saw the brass
  # key on the floor, Maren and the way out, all still as they were.
  # "changed" also saw an oil lamp and Tobin Dunn, whose rows are gone now,
  # and Maren has picked up the key since: "Maren Vosk has the brass key
  # now.", "The oil lamp is gone.", "Tobin Dunn is no longer here."
  # "with_tobin" saw what "unchanged" saw and Tobin Reyes beside Maren: the
  # seen corpus's mover (`Eval::Arrival::Seen::Stage`), who is in the market
  # now, as a person the player left here and who may follow them back in.
  def leave!
    key = game.items.find_by!(name: "brass key")
    things = [ { "id" => key.id, "name" => key.name, "within" => nil, "how" => nil } ]
    people = [ { "id" => resident.id, "name" => resident.fullname, "dead" => false } ]
    people << { "id" => 920003, "name" => "Tobin Reyes", "dead" => false } if kase["left"] == "with_tobin"
    if kase["left"] == "changed"
      things << { "id" => -920010, "name" => "oil lamp", "within" => nil, "how" => nil }
      people << { "id" => 920003, "name" => "Tobin Dunn", "dead" => false }
      key.update!(location: nil, character: resident)
    end
    seen = { "room" => room.id, "at" => (story.start_time + 30.minutes).to_i, "things" => things, "people" => people,
             "ways_out" => [ { "room" => origin.id, "name" => origin.name } ] }
    game.commands.create!(command: "go Market", request_token: "arrival-bench-left", status: "completed",
      result_scene: @previous, journal: { "version" => 1, "steps" => { "left" => seen.to_json,
                                                                       "moved" => { "record" => "Scene", "id" => @previous.id } } })
  end

  def generator_time = story.start_time + 2.hours + 1.minute

  # THE ARRIVAL REQUEST THE ENGINE BUILDS for this staged case -- the one a
  # turn walking into the room sends, or, for an opening, the one a new
  # world's first scene is written from -- built from the staged rows with
  # nothing played: `{system, user, schema, history}`.
  def request
    Playthrough::Requests.build(:arrival, playthrough: game&.id, location: room.id, previous_scene: @previous&.id,
                                          opening: kase["opening"] ? true : false)
  end

  # THE SAME REQUEST AS THIS GAME'S OWN ARRIVAL WRITER BUILDS IT
  # (`Scene::Generator`), which still writes a world's opening arrival and the
  # Ruby reference loop's: the golden vectors hold the two builders to the same
  # bytes (`EngineVectors::KeptRequests`).
  def generator_request
    at = generator.story_timestamp
    { "system" => generator.system_prompt,
      "user" => generator.arrival_prompt(generator.returning?, room.time_since_last_visit(generator.chain_head, at), generator.characters_present),
      "schema" => JSON.parse(JSON.generate(Scene::Schema.new.to_json_schema)), "history" => [] }
  end

  def facts
    context = game && Scene::ArrivalContext.new(game, location: room, at: generator.story_timestamp)
    floor = context ? context.floor.map(&:name) : []
    { "room" => room.name, "moved" => !kase["opening"], "protagonist" => [ player.fullname, player.nickname ],
      "places" => story.locations.pluck(:name).index_with(&:itself), "exits" => room.exits.pluck(:name),
      "present" => (generator.characters_present - [ player ]).map(&:fullname),
      "floor" => floor, "carried" => context ? context.carried.map(&:name) : [],
      "elsewhere" => floor.map { |name| { "name" => name, "whereabouts" => room.name, "here" => true } },
      "current" => context&.facts, "required" => kase.fetch("facts"), "returning" => kase["state"] == "returning" }
  end
end
