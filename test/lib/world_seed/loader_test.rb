require "test_helper"

class WorldSeed::LoaderTest < ActiveSupport::TestCase
  test "loads a world with no model call at all" do
    # Nothing in the seed path may reach an agent: seeding has to work with no
    # API key, no ollama and no network.
    BaseAgent.stub(:new, -> { flunk "loading a seed file asked a model something" }) do
      story = WorldSeed::Loader.new(document).load!

      assert_equal "A Seeded World", story.title
      assert_equal %w[Ashfolk Riverkin], story.universe.races.order(:name).pluck(:name)
      assert_equal [ "The Office", "The Closet", "The Hallway" ], story.locations.order(:id).pluck(:name)
      assert_equal "The Office", story.opening_location.name
    end
  end

  test "writes both directions of every connection" do
    story = WorldSeed::Loader.new(document).load!
    office, closet = story.locations.where(name: [ "The Office", "The Closet" ]).order(:id).to_a

    assert_equal [ "The Closet", "The Hallway" ], office.exits.order(:id).pluck(:name)
    assert_equal [ "The Office" ], closet.exits.pluck(:name)
    assert_equal 4, LocationConnection.where(location: story.locations).count
  end

  test "derives time_to_travel rather than reading it from the file" do
    story = WorldSeed::Loader.new(document).load!
    connection = LocationConnection.find_by(location: story.opening_location)

    assert_equal "about a minute", connection.time_to_travel
  end

  test "loading twice updates rather than duplicates" do
    WorldSeed::Loader.new(document).load!

    edited = document
    edited["story"]["genre"] = "revised genre"
    edited["locations"].first["description"] = "A revised office."

    assert_no_difference [ "Story.count", "Universe.count", "Race.count", "Location.count", "LocationConnection.count", "Character.count", "Item.count", "Scene.count" ] do
      WorldSeed::Loader.new(edited).load!
    end

    story = Story.find_by(title: "A Seeded World")
    assert_equal "revised genre", story.genre
    assert_equal "A revised office.", story.opening_location.description
  end

  # A NAME OUTSIDE ASCII FINDS ITS OWN ROW. SQLite's `LOWER()` folds ASCII
  # only, so a lookup that compared it with a Ruby-downcased name missed a
  # person whose name opens on "É", built a second one, and the uniqueness
  # validation refused it -- re-seeding the world raised. See `SameName`.
  test "loading twice finds a person whose name opens outside ASCII" do
    accented = JSON.parse(document.to_json.gsub("Vesper Aal", "Émile Aal"))
    WorldSeed::Loader.new(accented).load!

    assert_no_difference [ "Character.count", "Scene.count" ] do
      WorldSeed::Loader.new(accented).load!
    end
    story = Story.find_by(title: "A Seeded World")
    assert_equal 1, story.characters.where(fullname: "Émile Aal").count
    assert_includes story.scenes.flat_map(&:characters).map(&:fullname), "Émile Aal"
  end

  test "matches on natural keys, not ids" do
    first = WorldSeed::Loader.new(document).load!
    # A different world in between, so a second load cannot land on the same ids.
    create(:story)

    assert_equal first.id, WorldSeed::Loader.new(document).load!.id
  end

  test "re-seeding cancels unfinished generation only for the rooms the file reasserts" do
    story = WorldSeed::Loader.new(document).load!
    receipt = {
      "phase" => "detail_pending", "slots" => [],
      "detail" => { "description" => "Superseded generated detail.", "lore" => "An abandoned account.",
                    "items" => [], "people" => [] }
    }
    opening = story.opening_location
    hallway = story.locations.find_by!(name: "The Hallway")
    extra = create(:location, :stub, story: story, name: "An Unseeded Workshop", generation_checkpoint: receipt)
    opening.update!(generation_checkpoint: receipt)
    hallway.update!(generation_checkpoint: receipt)

    WorldSeed::Loader.new(document).load!

    assert_nil opening.reload.generation_checkpoint
    assert_nil hallway.reload.generation_checkpoint
    assert_predicate hallway, :stub?
    assert_equal receipt, extra.reload.generation_checkpoint
    BaseAgent.stub(:new, ->(*) { flunk "seeded completed prose must not resume an abandoned model answer" }) do
      Location::Generator.new(opening).realize!
    end
    assert_equal "An office.", opening.reload.description
  end

  test "loads a character with its race, protagonist flag and items" do
    story = WorldSeed::Loader.new(document).load!
    character = story.protagonist

    assert_equal "Vesper Aal", character.fullname
    assert_equal "Riverkin", character.race.name
    assert_equal story, character.race.universe.stories.first
    assert character.is_protagonist?
    assert_equal story, story.protagonist.story
    assert_equal [ "A Daybook" ], character.items.pluck(:name)
  end

  # --- the stat block, which a hand-authored world IS the decision about ------

  # `WorldSeed::Loader::STAT_KEYS` is all five: the level, the hit die and the
  # three abilities. A whole sheet, because that is what the file carries or
  # nothing.
  def sheet(level: 1, hit_die: 8, strength: 12, dexterity: 10, will: 14)
    { "level" => level, "hit_die" => hit_die, "strength" => strength,
      "dexterity" => dexterity, "will" => will }
  end

  test "loads a character's stat block when the file gives one" do
    world = document
    world["characters"].first["stats"] = sheet(level: 2, hit_die: 10)

    character = WorldSeed::Loader.new(world).load!.protagonist

    assert_equal [ 2, 10 ], [ character.level, character.hit_die ]
    assert_equal 16, character.max_hp
  end

  # THE ABILITIES ARE THE FILE'S DECISION TOO, and they are not part of
  # `#max_hp`: the captain's ruling that the body's capacity is the hit die and
  # nothing else. This is that stated as a test -- the maximum for a d10 at
  # level 2 is 16 whatever the will says.
  test "loads a character's three abilities, and none of them touches the maximum" do
    world = document
    world["characters"].first["stats"] = sheet(level: 2, hit_die: 10, strength: 7, dexterity: 15, will: 18)

    character = WorldSeed::Loader.new(world).load!.protagonist

    assert_equal [ 7, 15, 18 ], [ character.strength, character.dexterity, character.will ]
    assert_predicate character, :abilities?
    assert_equal 16, character.max_hp
  end

  # NOTHING IS ROLLED ON LOAD. A file that says nothing about a body leaves the
  # columns exactly as they are, so a re-seed cannot quietly rewrite a world
  # because somebody edited a different part of the file.
  test "a character the file gives no stats to gets none" do
    character = WorldSeed::Loader.new(document).load!.protagonist

    assert_not_predicate character, :stat_block?
    assert_not_predicate character, :abilities?
  end

  test "re-seeding re-asserts the file's whole sheet over a played world" do
    world = document
    world["characters"].first["stats"] = sheet(hit_die: 10, strength: 15)
    story = WorldSeed::Loader.new(world).load!
    story.protagonist.update!(hit_die: 6, strength: 3)

    WorldSeed::Loader.new(world).load!

    assert_equal [ 10, 15 ], [ story.protagonist.reload.hit_die, story.protagonist.strength ]
  end

  # ALL FIVE KEYS OR NONE. The record refuses the two halves separately; the FILE
  # is held to the whole sheet, because a hand-authored world is the decision and
  # a half-authored one is an editing slip.
  test "rejects a stats mapping with only some of the five keys" do
    [ { "level" => 1 }, { "level" => 1, "hit_die" => 8 },
      { "level" => 1, "hit_die" => 8, "strength" => 12 } ].each do |partial|
      world = document
      world["characters"].first["stats"] = partial

      error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
      assert_match(/all of them together or none/, error.message)
    end
  end

  test "rejects a hit die the engine would never roll" do
    world = document
    world["characters"].first["stats"] = sheet(hit_die: 7)

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
    assert_match(/hit die 7/, error.message)
  end

  test "rejects a level outside the declared range" do
    world = document
    world["characters"].first["stats"] = sheet(level: 0)

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
    assert_match(/level 0/, error.message)
  end

  # 3d6 CANNOT COME UP 2 OR 19, so a number outside `Character::ABILITY_RANGE`
  # came from somewhere that is not the engine -- and the file's error names the
  # person and the ability, which is what somebody editing YAML needs.
  test "rejects an ability outside the range 3d6 rolls" do
    [ [ :strength, 19 ], [ :dexterity, 2 ], [ :will, 0 ] ].each do |ability, score|
      world = document
      world["characters"].first["stats"] = sheet(**{ ability => score })

      error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
      assert_match(/#{ability} #{score}/, error.message)
    end
  end

  # WHAT IS LYING IN A ROOM, which is the closed set `take` resolves against and
  # the only way a world can carry anything takeable at all.
  # --- a world that contains an enemy ---------------------------------------

  test "loads a monstrous race and a hostile character straight through" do
    world = document
    world["universe"]["races"] << { "name" => "Nocturna-Blighted", "monstrous" => true,
                                    "description" => "What is left when somebody stands too long under the glow." }
    world["characters"] << monster

    story = WorldSeed::Loader.new(world).load!
    marek = story.characters.find_by(fullname: "Marek Sollen")

    assert_predicate story.universe.races.find_by(name: "Nocturna-Blighted"), :monstrous?
    assert_predicate marek, :hostile?
    assert_equal [ marek ], story.playthroughs.new.foes_in(story.locations.find_by(name: "The Closet"))
  end

  test "a race the file says nothing about is a people, and a character it says nothing about is not hostile" do
    story = WorldSeed::Loader.new(document).load!

    assert_equal [], story.universe.monstrous_races.to_a
    assert_equal [], story.characters.hostile.to_a
  end

  # A RACE THAT ALREADY EXISTS AND CHANGED IS WRITTEN BACK. It was not, before
  # the monstrous flag needed it to be: `has_many` saves the new records in a
  # collection and leaves the changed ones alone, so editing a race's
  # description in a seed file and re-seeding did nothing at all.
  test "re-seeding writes an edited race description back" do
    WorldSeed::Loader.new(document).load!

    edited = document
    edited["universe"]["races"].first["description"] = "Delta-born, and done being unimpressed."
    story = WorldSeed::Loader.new(edited).load!

    assert_equal "Delta-born, and done being unimpressed.",
                 story.universe.races.find_by(name: "Riverkin").description
  end

  # THE FILE IS THE DECISION AND IT RE-ASSERTS ITSELF, in both directions. A
  # world that disarms its monster and is re-seeded has a disarmed monster --
  # which a flag only ever written one way could never do.
  test "re-seeding takes hostility and monstrousness off when the file drops them" do
    armed = document
    armed["universe"]["races"] << { "name" => "Nocturna-Blighted", "monstrous" => true,
                                    "description" => "What is left when somebody stands too long under the glow." }
    armed["characters"] << monster
    WorldSeed::Loader.new(armed).load!

    disarmed = document
    disarmed["universe"]["races"] << { "name" => "Nocturna-Blighted", "monstrous" => false,
                                       "description" => "What is left when somebody stands too long under the glow." }
    disarmed["characters"] << monster.merge("hostile" => false)
    story = WorldSeed::Loader.new(disarmed).load!

    assert_not_predicate story.characters.find_by(fullname: "Marek Sollen"), :hostile?
    assert_not_predicate story.universe.races.find_by(name: "Nocturna-Blighted"), :monstrous?
  end

  # --- what the player calls somebody ----------------------------------------

  test "loads what the player calls a person, stripped and each once, and none for a person the file says nothing about" do
    world = document
    world["characters"].last["called"] = [ "mother", " ma ", "mother" ]

    story = WorldSeed::Loader.new(world).load!

    assert_equal %w[mother ma], story.characters.find_by(fullname: "Corbel Ashe").called
    assert_equal [], story.characters.find_by(fullname: "Vesper Aal").called
  end

  # THE FILE RE-ASSERTS ITSELF in both directions, like `hostile`: deleting
  # the words from the file and re-seeding takes them off the record.
  test "re-seeding takes what the player calls a person off when the file drops it" do
    called = document
    called["characters"].last["called"] = [ "mother" ]
    WorldSeed::Loader.new(called).load!

    story = WorldSeed::Loader.new(document).load!

    assert_equal [], story.characters.find_by(fullname: "Corbel Ashe").called
    stored = Character.connection.select_value(story.characters.where(fullname: "Corbel Ashe").select(:called).to_sql)
    assert_nil stored, "no names is a null, as before the column"
  end

  test "rejects a `called` that is not a list of names" do
    [ "mother", [ "mother", "" ], [ 3 ], { "mother" => true } ].each do |called|
      world = document
      world["characters"].last["called"] = called

      error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
      assert_match(/Corbel Ashe.*a list of the names the player calls them/, error.message)
    end
  end

  test "rejects a hostile character with no body" do
    world = document
    world["universe"]["races"] << { "name" => "Nocturna-Blighted", "monstrous" => true,
                                    "description" => "What is left when somebody stands too long under the glow." }
    world["characters"] << monster.except("stats")

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
    assert_match(/a foe needs a body/, error.message)
  end

  test "loads a room's danger and defaults the rest to safe" do
    world = document
    world["locations"].find { |room| room["name"] == "The Closet" }["danger"] = "dangerous"

    story = WorldSeed::Loader.new(world).load!

    assert_equal "dangerous", story.locations.find_by(name: "The Closet").danger
    assert_equal Location::SAFE, story.locations.find_by(name: "The Office").danger
    assert_predicate story.locations.find_by(name: "The Closet"), :dangerous?
  end

  # THE SAME BOTH-DIRECTIONS RULE, one table over: a stale "dangerous" would
  # keep a world writing monsters into a room its author had made safe.
  test "re-seeding takes a room's danger off when the file drops it" do
    dangerous = document
    dangerous["locations"].find { |room| room["name"] == "The Closet" }["danger"] = "deadly"
    WorldSeed::Loader.new(dangerous).load!

    story = WorldSeed::Loader.new(document).load!

    assert_equal Location::SAFE, story.locations.find_by(name: "The Closet").danger
  end

  # HOW POPULATED THE FILE SAYS A ROOM IS, and the difference from `danger` one
  # test up: an absent key is NIL rather than a default. Nil is *nobody picked a
  # word*, which the engine rolls one for; `nobody` is a file saying the place is
  # empty (`Location::Population`).
  test "loads how populated a room is and leaves the rest for the engine to decide" do
    world = document
    world["locations"].find { |room| room["name"] == "The Closet" }["population"] = "nobody"

    story = WorldSeed::Loader.new(world).load!

    assert_equal "nobody", story.locations.find_by(name: "The Closet").population
    assert_nil story.locations.find_by(name: "The Office").population
  end

  # THE SAME BOTH-DIRECTIONS RULE: a stale `a crowd` would keep the engine
  # writing people into a room its author had emptied, with no way to undo it
  # from the file.
  test "re-seeding takes a room's population off when the file drops it" do
    peopled = document
    peopled["locations"].find { |room| room["name"] == "The Closet" }["population"] = "a crowd"
    WorldSeed::Loader.new(peopled).load!

    story = WorldSeed::Loader.new(document).load!

    assert_nil story.locations.find_by(name: "The Closet").population
  end

  test "rejects a population the engine has no band for" do
    world = document
    world["locations"].first["population"] = "heaving"

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
    assert_match(/there is: #{Regexp.escape(Location::Population::LABELS.join(", "))}/, error.message)
  end

  # THE STORY'S OWN LIMITS, in both directions: a file with `limits:` writes
  # them, and one without writes nil, which is the ordinary twelve and sixty --
  # so taking `limits:` out and re-seeding gives the ordinary world back.
  test "loads the story's own limits and takes them off when the file drops them" do
    world = document
    world["story"]["limits"] = { "people" => 20, "things" => 200 }

    story = WorldSeed::Loader.new(world).load!

    assert_equal [ 20, 200 ], [ story.people_limit, story.things_limit ]
    assert_equal 20, Character::Registry.story_limit(story)
    assert_equal 200, Item::Registry.story_limit(story)

    story = WorldSeed::Loader.new(document).load!

    assert_equal [ nil, nil ], [ story.people_limit, story.things_limit ]
    assert_equal Character::Registry::MAX_PER_STORY, Character::Registry.story_limit(story)
    assert_equal Item::Registry::MAX_PER_STORY, Item::Registry.story_limit(story)
  end

  test "an absent limit key is nil" do
    world = document
    world["story"]["limits"] = { "people" => 20 }

    story = WorldSeed::Loader.new(world).load!

    assert_equal 20, story.people_limit
    assert_nil story.things_limit
  end

  test "rejects a limit that is not a whole number above zero" do
    [ "20", 2.5, 0, -1, true ].each do |value|
      world = document
      world["story"]["limits"] = { "people" => value }

      error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
      assert_match(/`limits: people` is #{Regexp.escape(value.inspect)}/, error.message)
    end
    assert_nil Story.find_by(title: "A Seeded World")
  end

  test "rejects a limit the engine has no reader for" do
    world = document
    world["story"]["limits"] = { "people" => 20, "rooms" => 4 }

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
    assert_match(/`limits:` has rooms; there is: people, things/, error.message)
  end

  # A FLOOR (`Floor`): its row, every key in both directions, and the footprint
  # the loader derives from its count so it is a place before anybody walks in.
  test "seeds a floor with its row and the footprint its count derives" do
    story = WorldSeed::Loader.new(floors_world).load!
    upper, lower = %w[The\ Upper\ Floor The\ Lower\ Floor].map { |name| story.locations.find_by!(name: name) }

    assert_equal [ 4, "uneasy", "none", lower ], upper.floor.values_at(:rooms, :danger, :hazard).push(upper.floor.down_location)
    assert_equal [ 2, "dangerous", "unlit", nil ], lower.floor.values_at(:rooms, :danger, :hazard).push(lower.floor.down_location)
    assert_equal [ 12, 12 ], [ upper.width, upper.depth ]
    assert_equal [ 12, 6 ], [ lower.width, lower.depth ]
    assert_equal "warren", upper.kind
    assert_predicate upper, :place?
    assert_nil story.locations.find_by!(name: "The Old Cellar").floor
  end

  test "an absent floor key writes nil, and a place the file stops calling a floor is not one" do
    WorldSeed::Loader.new(floors_world).load!

    world = floors_world
    upper = world["locations"].find { |row| row["name"] == "The Upper Floor" }
    upper["floor"] = { "rooms" => 4 }
    world["locations"].find { |row| row["name"] == "The Lower Floor" }.except!("floor", "kind")
    story = WorldSeed::Loader.new(world).load!

    floor = story.locations.find_by!(name: "The Upper Floor").floor
    assert_equal [ 4, nil, nil, nil ], [ floor.rooms, floor.danger, floor.hazard, floor.down_location_id ]
    assert_nil story.locations.find_by!(name: "The Lower Floor").floor
    assert_equal 1, Floor.where(location: story.locations).count
  end

  # VISION principle 7: a floor is laid out once. A re-seed that changes its
  # count after that changes the row and nothing it drew.
  test "re-seeding a laid-out floor changes its row and leaves its rooms and footprint alone" do
    story = WorldSeed::Loader.new(floors_world).load!
    upper = story.locations.find_by!(name: "The Upper Floor")
    Location::Interior.lay_out!(upper)
    rooms = upper.child_locations.order(:id).pluck(:id, :x, :y, :z, :width, :depth)

    world = floors_world
    world["locations"].find { |row| row["name"] == "The Upper Floor" }["floor"]["rooms"] = 9
    WorldSeed::Loader.new(world).load!

    upper.reload
    assert_equal 9, upper.floor.rooms
    assert_equal [ 12, 12 ], [ upper.width, upper.depth ]
    assert_equal rooms, upper.child_locations.order(:id).pluck(:id, :x, :y, :z, :width, :depth)
  end

  test "rejects a floor the engine could not lay out as the file says" do
    {
      ->(floor, _) { floor["rooms"] = "4" } => /`floor: rooms: "4"`; a floor is a whole number of rooms from 1 to 1000/,
      ->(floor, _) { floor["rooms"] = 0 } => /`floor: rooms: 0`/,
      ->(floor, _) { floor["rooms"] = 1001 } => /`floor: rooms: 1001`/,
      ->(floor, _) { floor["rooms"] = 1 } => /has a way down and `floor: rooms: 1`/,
      ->(floor, _) { floor["danger"] = "deadly" } => /`floor: danger: "deadly"`; there is: safe, uneasy, dangerous/,
      ->(floor, _) { floor["hazard"] = "lava" } => /`floor: hazard: "lava"`; there is: none, flooded/,
      ->(floor, _) { floor["wardens"] = 2 } =>
        /`floor:` has wardens; there is: rooms, danger, hazard, down, monster_level, guards, levels_up, minutes, safe_rooms, healing/,
      ->(floor, _) { floor["safe_rooms"] = "1" } => /`floor: safe_rooms: "1"`; a floor has a whole number of safe rooms from 0/,
      ->(floor, _) { floor["safe_rooms"] = -1 } => /`floor: safe_rooms: -1`/,
      ->(floor, _) { floor["safe_rooms"] = 3 } => /`floor: safe_rooms: 3` and `rooms: 4`; .* at most rooms - 2/,
      ->(floor, _) { floor["healing"] = "draughts" } => /`floor: healing:` must be a map of count, name, description/,
      ->(floor, _) { floor["healing"] = { "count" => 1, "name" => "draught", "description" => "A vial.", "cure" => 8 } } =>
        /`floor: healing:` has cure; there is: count, name, description/,
      ->(floor, _) { floor["healing"] = { "count" => -1 } } => /`floor: healing: count: -1`; a floor leaves a whole number/,
      ->(floor, _) { floor["healing"] = { "count" => 1.5, "name" => "draught", "description" => "A vial." } } =>
        /`floor: healing: count: 1.5`/,
      ->(floor, _) { floor["healing"] = { "count" => 2, "name" => " ", "description" => "A vial." } } =>
        /leaves 2 healing thing\(s\) with no name;/,
      ->(floor, _) { floor["healing"] = { "count" => 2, "name" => "draught" } } => /with no description;/,
      ->(_, row) { row["sanctuary"] = "yes" } => /`sanctuary: "yes"`; it is true or false/,
      ->(floor, _) { floor["levels_up"] = "yes" } => /`floor: levels_up: "yes"`; it is true or false/,
      ->(floor, _) { floor["minutes"] = 0 } => /`floor: minutes: 0`; a floor falls a positive whole number of story minutes/,
      ->(floor, _) { floor["minutes"] = "soon" } => /`floor: minutes: "soon"`/,
      ->(floor, _) { floor["down"] = "The Old Cellar" } => /goes down to "The Old Cellar", which is not a `floor:` location/,
      ->(floor, _) { floor["down"] = "The Upper Floor" } => /"The Upper Floor" goes down to itself/,
      ->(_, row) { row["width"] = 12 } => /is a floor and carries width; a floor's footprint is derived/,
      ->(_, row) { row["z"] = 0 } => /is a floor and carries z/,
      ->(_, row) { row.merge!("detail_level" => "realized", "description" => "A floor.", "lore" => "Old.") } =>
        /is a floor and is `detail_level: "realized"`/,
      ->(_, row) { row["kind"] = "cave" } => /`kind: "cave"`; there is: house, farmhouse/
    }.each do |edit, message|
      world = floors_world
      row = world["locations"].find { |candidate| candidate["name"] == "The Upper Floor" }
      edit.call(row["floor"], row)

      error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
      assert_match message, error.message
    end
    assert_nil Story.find_by(title: "Two Floors and a Key")
  end

  # WHETHER A FLOOR RAISES A LEVEL (stage 5), in both directions on every load:
  # taking the key out writes false again.
  test "seeds whether a floor raises a level, and an absent key writes false" do
    world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/three-floors-that-raise-you.yml").read)
    story = WorldSeed::Loader.new(world).load!
    first = story.locations.find_by!(name: "The First Floor")

    assert_equal [ true, true, true ], story.locations.joins(:floor).order(:id).map { |place| place.floor.levels_up }

    world["locations"].find { |row| row["name"] == "The First Floor" }["floor"].delete("levels_up")
    WorldSeed::Loader.new(world).load!
    assert_equal false, first.reload.floor.levels_up
    assert_equal false, floors_world.then { |file| WorldSeed::Loader.new(file).load! }
                                    .locations.find_by!(name: "The Upper Floor").floor.levels_up
  end

  # WHETHER A FLOOR FALLS (stage 6), in both directions on every load: taking
  # the key out writes nil again.
  test "seeds a floor's countdown, and an absent key writes none" do
    world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-floor-that-falls.yml").read)
    story = WorldSeed::Loader.new(world).load!
    first = story.locations.find_by!(name: "The First Floor")

    assert_equal [ 30, nil ], story.locations.joins(:floor).order(:id).map { |place| place.floor.minutes }

    world["locations"].find { |row| row["name"] == "The First Floor" }["floor"].delete("minutes")
    WorldSeed::Loader.new(world).load!
    assert_nil first.reload.floor.minutes
  end

  # WHAT A FLOOR IS STOCKED WITH (stage 7), in both directions on every load:
  # taking the keys out writes 0, 0, nil, nil again. And a sanctuary on any
  # place, likewise.
  test "seeds a floor's supplies and a sanctuary, and absent keys write none" do
    world = stocked_world
    world["locations"].find { |row| row["name"] == "The Landing" }["sanctuary"] = true
    story = WorldSeed::Loader.new(world).load!
    floor = story.locations.find_by!(name: "The Stocked Floor").floor
    landing = story.locations.find_by!(name: "The Landing")

    assert_equal [ 1, 2, "red draught" ], [ floor.safe_rooms, floor.healing_count, floor.healing_name ]
    assert_match(/Drinking it closes wounds/, floor.healing_description)
    assert_predicate landing, :sanctuary?
    assert_empty Item.in_story(story).where.not(supply: nil), "nothing is stocked until the floor is laid out"

    floor_row = world["locations"].find { |row| row["name"] == "The Stocked Floor" }["floor"]
    floor_row.delete("safe_rooms")
    floor_row.delete("healing")
    world["locations"].find { |row| row["name"] == "The Landing" }.delete("sanctuary")
    WorldSeed::Loader.new(world).load!

    assert_equal [ 0, 0, nil, nil ], floor.reload.then { |row| [ row.safe_rooms, row.healing_count, row.healing_name, row.healing_description ] }
    assert_not_predicate landing.reload, :sanctuary?
  end

  # A floor is stocked once, for the world, when it is laid out (renderedstep/engine
  # `realize.rs` `lay_out` and `leave_supply`), and never again: a re-seed
  # never writes, moves or removes a supply row, nor unsets a safe room, even
  # when the file now stocks the floor with nothing and names a thing of the
  # supply's name elsewhere.
  #
  # HOW MANY ROOMS THE FLOOR GETS IS NOT THIS TEST'S TO ASSUME. `.lay_out!`
  # rolls from the story's and the place's ids (`Location::Interior`'s header)
  # and does not read the file's `rooms: 4`, so the count moves with whatever
  # ids this worker's database hands out. Anything from two up is a real
  # layout (`Location::Interior::ROOMS_PER_STOREY`). An earlier `rooms.fourth`
  # was nil for about one id pair in seven. So the rooms are taken from the
  # far ends of the non-entry rooms, which exist in any layout.
  test "re-seeding a laid-out floor leaves its supplies and its safe room" do
    story = WorldSeed::Loader.new(stocked_world).load!
    place = story.locations.find_by!(name: "The Stocked Floor")
    Location::Interior.lay_out!(place)
    _entry, *beyond = place.child_locations.order(:id).to_a
    assert_not_empty beyond, "a laid-out floor has a room besides its entry"
    safe_room = beyond.last
    safe_room.update!(sanctuary: true, population: "nobody")
    draughts = [ beyond.first, safe_room ].map { |room| create(:item, :supply, location: room) }

    world = stocked_world
    floor_row = world["locations"].find { |row| row["name"] == "The Stocked Floor" }["floor"]
    floor_row.delete("safe_rooms")
    floor_row.delete("healing")
    landing = world["locations"].find { |row| row["name"] == "The Landing" }
    landing["items"] = [ { "name" => "red draught", "description" => "A vial somebody left on the landing." } ]
    WorldSeed::Loader.new(world).load!

    assert_equal [ 0, 0 ], place.floor.reload.then { |row| [ row.safe_rooms, row.healing_count ] }
    assert_predicate safe_room.reload, :sanctuary?
    assert_equal draughts.map { |item| [ item.id, item.location_id, "floor" ] },
                 draughts.map { |item| item.reload.then { |row| [ row.id, row.location_id, row.supply ] } }
    assert_equal [ nil ], story.locations.find_by!(name: "The Landing").items.pluck(:supply),
                 "the landing's draught is the file's own thing, beside the floor's"
  end

  # WHO STANDS ON A FLOOR (stage 3): its monster level on the row, and its
  # guards posted to it, absent until the engine lays the floor out.
  test "seeds a floor's monster level and posts its guards, in both directions" do
    story = WorldSeed::Loader.new(guarded_world).load!
    upper = story.locations.find_by!(name: "The Upper Floor")
    brask = story.characters.find_by!(fullname: "Brask the Stairwarden")

    assert_equal upper, brask.posted_to
    assert_nil brask.location
    assert_predicate brask, :deliberately_absent?
    assert_nil story.characters.find_by!(fullname: "Odile").posted_to_id
    assert_nil upper.floor.monster_level

    deeper = WorldSeed::Loader.new(deeper_world).load!
    assert_equal 4, deeper.locations.find_by!(name: "The Bottom Floor").floor.monster_level
    assert_nil deeper.locations.find_by!(name: "The Upper Floor").floor.monster_level

    world = guarded_world
    floor = world["locations"].find { |row| row["name"] == "The Upper Floor" }["floor"]
    floor.delete("guards")
    floor["monster_level"] = 2
    WorldSeed::Loader.new(world).load!

    assert_nil brask.reload.posted_to_id
    assert_equal 2, upper.reload.floor.monster_level

    WorldSeed::Loader.new(guarded_world).load!
    assert_nil upper.reload.floor.monster_level
    assert_equal upper, brask.reload.posted_to
  end

  # The engine stands a guard once, for the world, when it lays the floor out
  # (renderedstep/engine `realize.rs` `lay_out`), and never again: a re-seed
  # that wrote the file's `absent: true` over that would leave them nowhere.
  test "re-seeding after the floor is laid out leaves a placed guard where they stand" do
    story = WorldSeed::Loader.new(guarded_world).load!
    upper = story.locations.find_by!(name: "The Upper Floor")
    Location::Interior.lay_out!(upper)
    room = upper.child_locations.order(:id).second
    brask = story.characters.find_by!(fullname: "Brask the Stairwarden")
    brask.update!(location: room, deliberately_absent: false, x: room.x, y: room.y)

    WorldSeed::Loader.new(guarded_world).load!

    brask.reload
    assert_equal [ room.id, false, room.x, room.y, upper.id ],
                 [ brask.location_id, brask.deliberately_absent, brask.x, brask.y, brask.posted_to_id ]
  end

  test "before the floor is laid out, a re-seed writes the guard's absence as for anybody" do
    story = WorldSeed::Loader.new(guarded_world).load!
    brask = story.characters.find_by!(fullname: "Brask the Stairwarden")
    brask.update!(location: story.locations.find_by!(name: "The Landing"), deliberately_absent: false)

    WorldSeed::Loader.new(guarded_world).load!

    assert_nil brask.reload.location_id
    assert_predicate brask, :deliberately_absent?
  end

  test "rejects a monster level or a guard the engine could not stand on the floor" do
    brask = ->(world) { world["characters"].find { |row| row["fullname"] == "Brask the Stairwarden" } }
    {
      ->(floor, _) { floor["monster_level"] = "4" } => /`floor: monster_level: "4"`; a monster level is a character's level, 1..20/,
      ->(floor, _) { floor["monster_level"] = 0 } => /`floor: monster_level: 0`/,
      ->(floor, _) { floor["monster_level"] = 21 } => /`floor: monster_level: 21`/,
      ->(floor, _) { floor["monster_level"] = 2.0 } => /`floor: monster_level: 2.0`/,
      ->(floor, _) { floor["guards"] = "Brask the Stairwarden" } => /`floor: guards: "Brask the Stairwarden"`; it is a list/,
      ->(floor, _) { floor["guards"] = [ 7 ] } => /`floor: guards: \[7\]`; it is a list/,
      ->(floor, _) { floor["guards"] = [ "Nobody" ] } => /posts "Nobody", which is not a character of this file/,
      ->(_, world) { brask.call(world).delete("absent") } => /posts "Brask the Stairwarden", who is not `absent: true`/,
      ->(_, world) { brask.call(world).merge!("absent" => false, "location" => "The Landing") } =>
        /posts "Brask the Stairwarden", who is not `absent: true` with no `location`/,
      ->(_, world) { brask.call(world).delete("stats") } => /posts "Brask the Stairwarden", who has no `stats`/,
      ->(floor, _) { floor["guards"] = [ "Odile" ] } => /posts "Odile", who is the protagonist or a companion/,
      ->(_, world) { brask.call(world)["is_companion"] = true } => /posts "Brask the Stairwarden", who is the protagonist or a companion/,
      ->(_, world) { world["locations"].find { |row| row["name"] == "The Lower Floor" }["floor"]["guards"] = [ "Brask the Stairwarden" ] } =>
        /"Brask the Stairwarden" is posted to two floors, "The Upper Floor" and "The Lower Floor"/
    }.each do |edit, message|
      world = guarded_world
      edit.call(world["locations"].find { |row| row["name"] == "The Upper Floor" }["floor"], world)

      error = assert_raises(WorldSeed::Loader::InvalidWorld, message.inspect) { WorldSeed::Loader.new(world).load! }
      assert_match message, error.message
    end
    assert_nil Story.find_by(title: "A Guarded Stair")
  end

  test "rejects a way down no connection joins, and floors that go down into each other" do
    world = floors_world
    world["connections"].reject! { |row| row["between"] == [ "The Upper Floor", "The Lower Floor" ] }
    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
    assert_match(/goes down to "The Lower Floor", and no connection joins the two/, error.message)

    world = floors_world
    world["locations"].find { |row| row["name"] == "The Lower Floor" }["floor"]["down"] = "The Upper Floor"
    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
    assert_match(/these floors go down into each other: The Upper Floor -> The Lower Floor -> The Upper Floor/, error.message)
  end

  test "rejects a location the file puts inside a floor" do
    world = floors_world
    world["locations"] << { "name" => "A Drawn Room", "detail_level" => "stub", "parent" => "The Upper Floor",
                            "teaser" => "A room somebody drew by hand." }

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
    assert_match(/"A Drawn Room" has `parent: "The Upper Floor"`, which is a floor/, error.message)
  end

  # A TOWN (`Town`): its row, both keys in both directions, no footprint the
  # file did not give, and a building of it that carries a building's word.
  # Not laid out by the loader, and not given a box of its own either.
  test "seeds a town with its row, and a building of it keeps its building's word" do
    story = WorldSeed::Loader.load_file(Rails.root.join("lib/engine_sweep/worlds/a-town-of-three-streets.yml"))
    town = story.locations.find_by!(name: "Thornwick")

    assert_equal [ 3, true ], [ town.town.streets, town.town.square ]
    assert_nil town.box, "a town is laid out by the engine, never given a box of its own"
    assert_equal [ nil, nil ], [ town.width, town.depth ]
    assert_not town.town.laid_out?
    smithy = story.locations.find_by!(name: "The Smithy")
    assert_equal [ "smithy", town ], [ smithy.kind, smithy.parent_location ]
    assert_nil story.locations.find_by!(name: "The Inn").town
  end

  test "an absent square writes false, and a place the file stops calling a town is not one" do
    WorldSeed::Loader.new(town_world).load!

    world = town_world
    world["locations"].find { |row| row["name"] == "Thornwick" }["town"] = { "streets" => 5 }
    story = WorldSeed::Loader.new(world).load!
    assert_equal [ 5, false ], story.locations.find_by!(name: "Thornwick").town.slice(:streets, :square).values

    world = town_world
    world["locations"].find { |row| row["name"] == "Thornwick" }.delete("town")
    world["locations"].find { |row| row["name"] == "The Smithy" }.delete("kind")
    story = WorldSeed::Loader.new(world).load!
    assert_nil story.locations.find_by!(name: "Thornwick").reload.town
    assert_equal 0, Town.where(location: story.locations).count
  end

  # VISION principle 7: a town is laid out once. A re-seed after that changes
  # its row and nothing it drew, and keeps the footprint its streets were laid
  # out in, which the file never gave.
  test "re-seeding a laid-out town changes its row and leaves its streets and footprint alone" do
    story = WorldSeed::Loader.new(town_world).load!
    town = story.locations.find_by!(name: "Thornwick")
    town.update!(width: 40, depth: 40)
    create(:location, :stub, story: story, name: "Thornwick room 1", parent_location: town, kind: "square",
                             x: 0, y: 0, z: 0, width: 20, depth: 20)

    world = town_world
    world["locations"].find { |row| row["name"] == "Thornwick" }["town"]["streets"] = 8
    WorldSeed::Loader.new(world).load!

    town.reload
    assert_equal 8, town.town.streets
    assert_equal [ 40, 40 ], [ town.width, town.depth ]
    assert_equal [ "Thornwick room 1" ], town.town.streets_laid_out.map(&:name)
  end

  test "rejects a town the engine could not lay out as the file says" do
    {
      ->(town, _) { town["streets"] = "3" } => /`town: streets: "3"`; a town is a whole number of streets from 0 to 100/,
      ->(town, _) { town["streets"] = -1 } => /`town: streets: -1`/,
      ->(town, _) { town["streets"] = 101 } => /`town: streets: 101`/,
      ->(town, _) { town.delete("streets") } => /`town: streets: nil`/,
      ->(town, _) { town["square"] = "yes" } => /`town: square: "yes"`; it is true or false/,
      ->(town, _) { town["districts"] = 2 } => /`town:` has districts; there is: streets, square, plan/,
      ->(_, row) { row["town"] = 3 } => /`town:` must be a map of streets, square, plan, got 3/,
      ->(_, row) { row["floor"] = { "rooms" => 4 } } => /"Thornwick" is a town and a floor/,
      ->(_, row) { row["parent"] = "The North Road" } => /"Thornwick" is a town and has `parent: "The North Road"`/,
      ->(_, row) { row.merge!("x" => 0, "y" => 0, "z" => 0, "width" => 40, "depth" => 40) } => /"Thornwick" is a town and carries x, y, z/
    }.each do |edit, message|
      world = town_world
      row = world["locations"].find { |candidate| candidate["name"] == "Thornwick" }
      edit.call(row["town"], row)

      error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
      assert_match message, error.message
    end
    assert_nil Story.find_by(title: "A Town of Three Streets")
  end

  # A DESIGNED PLAN: the strips and plots a world file draws under its town,
  # written as rows in the file's order, with the count read off the plan.
  test "loads a town's plan as its strips and plots, and reads the count off it" do
    story = WorldSeed::Loader.new(planned_world).load!
    town = story.locations.find_by!(name: "Ashby").town

    assert_predicate town, :planned?
    assert_equal [ 3, true ], [ town.streets, town.square ]
    assert_equal [ [ 0, "square", 0, 0, 20, 20 ], [ 1, "street", 20, 7, 60, 6 ] ],
                 town.strips.first(2).map { |strip| [ strip.position, strip.kind, strip.x, strip.y, strip.width, strip.depth ] }
    cottage = town.plots.first
    assert_equal [ 0, 1, "north", 21, 0, 8, 7, 24, 6, nil, "The Cooper's Cottage" ],
                 [ cottage.position, cottage.strip, cottage.side, cottage.x, cottage.y, cottage.width, cottage.depth,
                   cottage.door_x, cottage.door_y, cottage.kind, cottage.building.name ]
    assert_equal [ "house" ] * 5, town.plots[1..5].map(&:kind)
    assert_equal "The Chapel", town.plots.last.building.name
    assert_nil town.plots.second.building
  end

  test "a re-seed rewrites a plan nobody has laid out, and leaves a laid-out one as it was" do
    WorldSeed::Loader.new(planned_world).load!
    world = planned_world
    world["locations"].find { |row| row["name"] == "Ashby" }["town"]["plan"]["plots"].pop
    story = WorldSeed::Loader.new(world).load!
    town = story.locations.find_by!(name: "Ashby").town
    assert_equal 6, town.plots.count

    place = town.location
    create(:location, :stub, story: story, name: "Ashby room 1", parent_location: place, kind: "square",
                             x: 0, y: 0, z: 0, width: 20, depth: 20)
    story = WorldSeed::Loader.new(planned_world).load!
    assert_equal 6, story.locations.find_by!(name: "Ashby").town.plots.count, "a laid-out plan is never laid out again"
  end

  test "rejects a plan the engine could not lay out as the file says" do
    {
      ->(plan) { plan["strips"] = [] } => /`town: plan:` must be a map of strips and plots, with at least one strip/,
      ->(plan) { plan["roads"] = [] } => /`town: plan:` must be a map of strips and plots/,
      ->(plan) { plan["strips"][0]["kind"] = "moat" } => /strip 0 has `kind: "moat"`/,
      ->(plan) { plan["strips"][0]["width"] = 0 } => /strip 0 needs whole-pace x and y and a positive width and depth/,
      ->(plan) { plan["plots"][0]["side"] = "up" } => /plot 0 has `side: "up"`/,
      ->(plan) { plan["plots"][0]["door"] = [ 24 ] } => /plot 0 has `door: \[24\]`/,
      ->(plan) { plan["plots"][1]["kind"] = "castle" } => /plot 1 has `kind: "castle"`/,
      ->(plan) { plan["plots"][1]["building"] = "The East Road" } => /plot 1 has `building: "The East Road"`, which is not a building of "Ashby"/,
      ->(plan) { plan["plots"][1]["colour"] = "red" } => /plot 1 has colour/,
      ->(plan) { plan["plots"][0]["strip"] = 9 } => /Ashby's plot 0 fronts strip 9, which the plan does not hold/,
      ->(plan) { plan["plots"][0]["y"] = -2 } => /Ashby's plot 0 \(8x7 paces at 21,-2 on storey 0\) is outside the town's footprint/,
      ->(plan) { plan["plots"][0]["side"] = "south" } => /Ashby's plot 0 stands south of strip 1 and does not share its north wall/,
      ->(plan) { plan["plots"][0]["door"] = [ 24, 5 ] } => /Ashby's plot 0's door cell at 24,5 is not on the edge it shares with strip 1/,
      ->(plan) { plan["plots"][1].merge!("x" => 25, "door" => [ 28, 6 ]) } => /Ashby's plots 0 and 1 overlap/
    }.each do |edit, message|
      world = planned_world
      edit.call(world["locations"].find { |row| row["name"] == "Ashby" }["town"]["plan"])

      error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
      assert_match message, error.message
    end
    assert_nil Story.find_by(title: "A Planned Town")
  end

  # A NAMED STRIP: the name is written on its row, and may be the name of a
  # room the file holds standing on its own, which the layout moves into the
  # town -- never a building, a town, a floor or another place's room.
  test "loads a strip's name, and one naming a room standing on its own" do
    story = WorldSeed::Loader.new(named_world).load!
    town = story.locations.find_by!(name: "Brindle").town

    assert_equal [ "the market square", "the long row", "The Mill Yard" ], town.strips.map(&:name)
    assert_nil story.locations.find_by!(name: "The Mill Yard").parent_location, "the layout moves it, not the load"
  end

  test "rejects a strip name that is no room's" do
    {
      ->(world, plan) { plan["strips"][1]["name"] = "  " } => /strip 1 has `name: "  "`/,
      ->(world, plan) { plan["strips"][1]["name"] = "x" * Location::RoomName::LIMIT } => /strip 1 has `name: "x+"`/,
      ->(world, plan) { plan["strips"][1]["name"] = "The Mill" } => /strip 1 is named "The Mill".*not a building, a town or a floor/,
      ->(world, plan) { plan["strips"][1]["name"] = "Brindle" } => /strip 1 is named "Brindle".*not a building, a town or a floor/,
      ->(world, plan) do
        world["locations"] << { "name" => "The Granary", "detail_level" => "stub", "kind" => "barn", "width" => 10, "depth" => 10 }
        world["locations"] << { "name" => "the loft", "detail_level" => "stub", "parent" => "The Granary" }
        plan["strips"][1]["name"] = "the loft"
      end => /strip 1 is named "the loft".*not a building, a town or a floor/,
      ->(world, plan) { plan["strips"][1]["name"] = "The Market Square" } => /strips 0 and 1 are both named/
    }.each do |edit, message|
      world = named_world
      edit.call(world, world["locations"].find { |row| row["name"] == "Brindle" }["town"]["plan"])

      error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
      assert_match message, error.message
    end
    assert_nil Story.find_by(title: "A Town of Named Strips")
  end

  # A STRIP'S STREET: written on its row, shared by the strips that are
  # stretches of it, and words a lot's name can end in.
  test "loads a strip's street, shared by the stretches of one street" do
    story = WorldSeed::Loader.new(street_world).load!
    town = story.locations.find_by!(name: "Wickham").town

    assert_equal [ nil, "Mill Lane", "Mill Lane" ], town.strips.map(&:street)
  end

  test "rejects a street a lot's name could not end in" do
    {
      "  " => /strip 1 has `street: "  "`/,
      "Mill Lane, west" => /strip 1 has `street: "Mill Lane, west"`.*no comma/,
      "Wickham Lane" => /strip 1 has `street: "Wickham Lane"`.*does not hold "Wickham"/,
      "x" * (Location::RoomName::LIMIT - 20) => /strip 1 has `street: "x+"`/,
      7 => /strip 1 has `street: 7`/
    }.each do |street, message|
      world = street_world
      world["locations"].find { |row| row["name"] == "Wickham" }["town"]["plan"]["strips"][1]["street"] = street

      error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
      assert_match message, error.message
    end
    assert_nil Story.find_by(title: "A Town of One Street in Stretches")
  end

  test "a planned town's count is its plan's: one given must agree" do
    world = planned_world
    world["locations"].find { |row| row["name"] == "Ashby" }["town"]["streets"] = 4
    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
    assert_match(/`town: streets: 4` and a plan of 3 street\(s\)/, error.message)

    world = planned_world
    world["locations"].find { |row| row["name"] == "Ashby" }["town"]["square"] = false
    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
    assert_match(/`town: square: false` and a plan whose first strip is a square/, error.message)

    world = planned_world
    world["locations"].find { |row| row["name"] == "Ashby" }["town"].merge!("streets" => 3, "square" => true)
    assert_predicate WorldSeed::Loader.new(world).load!.locations.find_by!(name: "Ashby").town, :planned?
  end

  test "accepts a town with a footprint of its own" do
    world = town_world
    world["locations"].find { |row| row["name"] == "Thornwick" }.merge!("width" => 60, "depth" => 40)

    assert_equal [ 60, 40 ], WorldSeed::Loader.new(world).load!.locations.find_by!(name: "Thornwick").slice(:width, :depth).values
  end

  test "rejects a location in a town that is neither a building nor a street, and a building's word on a room elsewhere" do
    world = town_world
    world["locations"] << { "name" => "A Loose Room", "detail_level" => "stub", "parent" => "Thornwick",
                            "teaser" => "A room with no shape." }
    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
    assert_match(/"A Loose Room" has `parent: "Thornwick"`, which is a town, and no footprint/, error.message)

    world = town_world
    world["locations"].find { |row| row["name"] == "The Smithy" }["parent"] = "The Shrine"
    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
    assert_match(/"The Smithy" has `kind: "smithy"`; there is:/, error.message)
  end

  # WHAT SORT OF PLACE A ROOM IS AND HOW CLUTTERED, on `population`'s terms: an
  # absent key is nobody picked, re-asserted in both directions, and a word the
  # list lacks is refused with the file and the room (`Location::Kind`).
  test "loads what sort of place a room is and how cluttered, and takes both off when the file drops them" do
    world = document
    world["locations"].find { |room| room["name"] == "The Closet" }.merge!("kind" => "storeroom", "density" => "cluttered")

    story = WorldSeed::Loader.new(world).load!
    closet = story.locations.find_by(name: "The Closet")
    assert_equal [ "storeroom", "cluttered" ], [ closet.kind, closet.density ]
    assert_nil story.locations.find_by(name: "The Office").kind

    WorldSeed::Loader.new(document).load!
    assert_equal [ nil, nil ], [ closet.reload.kind, closet.density ]
  end

  test "rejects a sort of place or a density the engine has no word for" do
    { "kind" => Location::Kind::KINDS, "density" => Location::Kind::DENSITIES }.each do |key, words|
      world = document
      world["locations"].first[key] = "ballroom"

      error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
      assert_match(/`#{key}: "ballroom"`; there is: #{Regexp.escape(words.join(", "))}/, error.message)
    end
  end

  # A PLACE MAY CARRY A BUILDING'S WORD: a stub with a footprint and no parent
  # is laid out as the building its file names (`Location::Generator`), so the
  # word is admitted there and kept on the row.
  test "admits a building's word on a place with a footprint and no parent" do
    world = document
    world["locations"] << { "name" => "The Shrine", "detail_level" => "stub", "kind" => "temple",
                            "teaser" => "A stone shrine.", "width" => 12, "depth" => 10 }

    story = WorldSeed::Loader.new(world).load!

    assert_equal "temple", story.locations.find_by(name: "The Shrine").kind
  end

  # AND NOWHERE ELSE: a room placed in a parent, or an outdoor stub with no
  # footprint, is a room a player stands in, and carries a room's word only.
  test "refuses a building's word on a room with a parent and on a stub with no footprint" do
    words = Regexp.escape(Location::Kind::KINDS.join(", "))

    placed = with_a_building
    placed["locations"].find { |row| row["name"] == "The Rusted Anchor room 1" }["kind"] = "temple"
    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(placed).load! }
    assert_match(/"The Rusted Anchor room 1" has `kind: "temple"`; there is: #{words}\z/, error.message)

    outdoor = document
    outdoor["locations"].find { |row| row["name"] == "The Hallway" }["kind"] = "temple"
    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(outdoor).load! }
    assert_match(/"The Hallway" has `kind: "temple"`; there is: #{words}\z/, error.message)
  end

  # --- what stands in a room, and what lies on it -------------------------

  def furnished(world = document)
    world["locations"].find { |room| room["name"] == "The Office" }["items"] = [
      { "name" => "desk", "description" => "A clerk's desk.", "properties" => "{}", "holds" => "closed" },
      { "name" => "ward stamp", "description" => "A brass stamp.", "properties" => "{}", "within" => "desk" }
    ]
    world["locations"].find { |room| room["name"] == "The Closet" }["items"] <<
      { "name" => "Desk", "description" => "The closet's own desk.", "properties" => "{}", "holds" => "top" }
    world
  end

  test "loads a fixture and what lies on it, and a fixture in each of two rooms under one name" do
    story = WorldSeed::Loader.new(furnished).load!
    office = story.locations.find_by(name: "The Office")
    desk = office.items.find_by(name: "desk")
    stamp = office.items.find_by(name: "ward stamp")

    assert_equal [ Item::FIXTURE, "closed", Item::IMMOVABLE ], [ desk.tier, desk.holds, desk.bulk ]
    assert_equal [ desk, "on" ], [ stamp.within, stamp.how ]
    assert_equal "top", story.locations.find_by(name: "The Closet").items.find_by(name: "Desk").holds

    WorldSeed::Loader.new(furnished).load!
    assert_equal 2, Item.in_story(story).templates.where(tier: Item::FIXTURE).count, "a re-seed finds each desk in its room"

    world = furnished
    world["locations"].find { |room| room["name"] == "The Office" }["items"].last.delete("within")
    WorldSeed::Loader.new(world).load!
    assert_equal [ nil, nil ], [ stamp.reload.within_id, stamp.how ], "a file that stops laying it on the desk puts it on the floor"
  end

  test "rejects a fixture that is not fixed, and a thing on a fixture that is not here" do
    [
      [ ->(items) { items.first["holds"] = "drawers" }, /`holds: "drawers"`; there is: nothing, top, hollow, closed/ ],
      [ ->(items) { items.first["bulk"] = "heavy" }, /is a fixture \(`holds:`\) with `bulk: heavy`/ ],
      [ ->(items) { items.last["within"] = "bookcase" }, /lies `within: "bookcase"`, which is no fixture/ ],
      [ ->(items) { items.first["holds"] = "nothing" }, /lies within "desk", which holds nothing/ ],
      [ ->(items) { items.last.merge!("x" => 1, "y" => 1) }, /its place in the room is the fixture's/ ]
    ].each do |change, message|
      world = furnished
      change.call(world["locations"].find { |room| room["name"] == "The Office" }["items"])

      error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
      assert_match message, error.message
    end
  end

  test "rejects two things of one name in one room when either is a fixture" do
    world = furnished
    world["locations"].find { |room| room["name"] == "The Office" }["items"] <<
      { "name" => "Desk", "description" => "A second desk.", "properties" => "{}" }

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
    assert_match(/one name in one room/, error.message)
  end

  test "rejects a danger the engine has no table for" do
    world = document
    world["locations"].first["danger"] = "a bit worrying"

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }
    assert_match(/there is: safe, uneasy, dangerous, deadly/, error.message)
  end

  def monster
    {
      "fullname" => "Marek Sollen", "race" => "Nocturna-Blighted", "location" => "The Closet",
      "hostile" => true, "stats" => sheet(hit_die: 10, strength: 14, dexterity: 8, will: 3),
      "nickname" => "the Ringer", "age" => 44, "sex" => "male",
      "is_protagonist" => false, "is_companion" => false,
      "backstory" => "He rang the hour for twenty-nine years.", "personality" => "Habit, and a terrible steadiness.",
      "appearance" => "Grey all the way through, and far too still.",
      "likes" => "The hour", "dislikes" => "A name said out loud",
      "fears" => "Nothing at all"
    }
  end

  test "loads an item lying in a location, in the room and in nobody's hands" do
    story = WorldSeed::Loader.new(document).load!
    closet = story.locations.find_by(name: "The Closet")
    index = closet.items.sole

    assert_equal "A Private Index", index.name
    assert_predicate index, :lying?
    assert_nil index.character
    assert_equal [ index ], Item.lying_in(closet).to_a
  end

  # THE KEY IS (story, name) AND NOT THE OWNER, because an item moves: `take`
  # and `drop` write the very columns the file declares. A file keyed on the
  # owner would look for the daybook in the hands it declares, miss the one the
  # player left on a shelf, and seed a second daybook.
  test "re-seeding a played world moves its items back rather than duplicating them" do
    story = WorldSeed::Loader.new(document).load!
    daybook = story.protagonist.items.sole
    closet = story.locations.find_by(name: "The Closet")

    # The player picks the index up and puts the daybook down, which is exactly
    # what `Playthrough::Turn#carry!` and `#put_down!` write.
    daybook.update!(character: nil, location: closet)
    # The closet stands on its own, so it was laid out and the index had a spot
    # on its floor; a thing picked up leaves it.
    closet.items.find_by(name: "A Private Index").update!(character: story.protagonist, location: nil,
                                                          **Location::Placement.unplaced)

    WorldSeed::Loader.new(document).load!

    assert_equal [ daybook.id ], story.protagonist.reload.items.pluck(:id)
    assert_equal [ "A Private Index" ], closet.reload.items.pluck(:name)
    assert_equal 2, Item.where(id: story.protagonist.item_ids + closet.item_ids).count
  end

  # A ROW ALREADY STORED KEEPS ITS CELL. A world file that leaves a thing's
  # spot to the roll gets the current roll on the next load (`#lay_out_rooms!`),
  # which is the world layer; a game's copy of the thing has its own spot, and
  # a re-seed never reaches it, so the wall-piece and door-cell rules move no
  # game that is being played.
  test "re-seeding leaves a played game's copy of a thing on the cell it stands on" do
    story = WorldSeed::Loader.new(document, lay_out: true).load!
    closet = story.locations.find_by(name: "The Closet")
    played = create(:playthrough, story: story, character: story.protagonist, current_location: closet)
    copy = played.items_lying_in(closet).find_by(name: "A Private Index")
    stands = closet.box.x + 1
    copy.update!(x: stands, y: closet.box.y)

    WorldSeed::Loader.new(document, lay_out: true).load!

    assert_equal [ stands, closet.box.y ], [ copy.reload.x, copy.y ]
  end

  # THE FILE RE-ASSERTS ITSELF OVER THE WORLD LAYER AND REACHES NO GAME AT ALL.
  # It used to reach into a party's hands, because before the captain's ruling
  # of 2026-09-04 a room item somebody had picked up WAS the world's only row --
  # so putting the room back meant taking the thing off the player. Now the
  # world's own row never left the closet, so re-seeding has nothing to take
  # back, and the copy in her hands is hers.
  test "re-seeding puts nothing back because the world's own row never moved, and leaves the party's copy alone" do
    story = WorldSeed::Loader.new(document).load!
    closet = story.locations.find_by(name: "The Closet")
    played = create(:playthrough, story: story, character: story.protagonist, current_location: closet)
    template = closet.items.templates.find_by(name: "A Private Index")
    copy = played.items_lying_in(closet).find_by(name: "A Private Index")
    carried!(played, copy)

    WorldSeed::Loader.new(document).load!

    assert_equal closet, template.reload.location
    assert_predicate template, :template?
    assert_predicate copy.reload, :carried?
    assert_equal played, copy.playthrough
    assert_equal [ "A Private Index" ], closet.reload.items.templates.pluck(:name)
  end

  # THE FILE OWNS THE STARTING INVENTORY AND NOT A PLAYER'S COPY OF IT. Every
  # playthrough carries its own copy of what the story starts the player with,
  # so `#find_item` searches the world's own rows first: re-asserting the file
  # onto a copy would take the daybook out of one player's hands and leave the
  # world's row wherever it was.
  test "re-seeding leaves each party's copy of the starting inventory alone" do
    story = WorldSeed::Loader.new(document).load!
    played = create(:playthrough, story: story, character: story.protagonist)
    copy = played.carried.sole

    WorldSeed::Loader.new(document).load!

    assert_equal [ "A Daybook" ], story.protagonist.reload.items.pluck(:name)
    assert_equal copy, played.carried.sole
    assert_equal played, copy.reload.playthrough
  end

  # WHAT IS WRITTEN ON A THING, carried by the file. A seeded room is realized by
  # the file rather than by a model call, so what a note in one says is whatever
  # the file says and nothing else -- and `Item::Inscriber` never runs for it.
  test "loads what is written on a readable thing" do
    written = document
    written["locations"].find { |place| place["name"] == "The Closet" }["items"].first.merge!(
      "readable" => true, "inscription" => "19 Thaw — 1188/12 — QUERY RAISED"
    )

    story = WorldSeed::Loader.new(written).load!
    index = story.locations.find_by(name: "The Closet").items.sole

    assert index.readable?
    assert index.inscribed?
    assert_equal "19 Thaw — 1188/12 — QUERY RAISED", index.inscription
  end

  test "a thing the file says nothing about has no writing on it" do
    story = WorldSeed::Loader.new(document).load!

    assert_not story.locations.find_by(name: "The Closet").items.sole.readable?
  end

  # `Item` refuses the pair the other way round inside the same transaction, so
  # the file would not load either way. This names the file and the item, which
  # is what somebody editing YAML needs.
  test "rejects an inscription on a thing the file did not mark readable" do
    bad = document
    bad["locations"].find { |place| place["name"] == "The Closet" }["items"].first["inscription"] = "Words on nothing."

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(bad).load! }

    assert_match(/A Private Index/, error.message)
    assert_match(/readable: true/, error.message)
  end

  # HOW HARD THE FILE SAYS A THING IS TO SHIFT. Absent means `handy`, which is
  # the column's default and what almost everything is.
  test "loads an item's bulk and defaults the rest to handy" do
    world = document
    world["locations"].find { |place| place["name"] == "The Closet" }["items"].first["bulk"] = "heavy"

    story = WorldSeed::Loader.new(world).load!

    assert_equal "heavy", Item.in_story(story).templates.find_by(name: "A Private Index").bulk
    assert_equal Item::HANDY, Item.in_story(story).templates.find_by(name: "A Daybook").bulk
  end

  # THE SAME BOTH-DIRECTIONS RULE the danger and the inscription already keep: a
  # stale `heavy` would go on costing a thrower five points after the file had
  # said the thing was light.
  test "re-seeding puts an item's bulk back when the file drops it" do
    heavy = document
    heavy["locations"].find { |place| place["name"] == "The Closet" }["items"].first["bulk"] = "immovable"
    WorldSeed::Loader.new(heavy).load!

    story = WorldSeed::Loader.new(document).load!

    assert_equal Item::HANDY, Item.in_story(story).templates.find_by(name: "A Private Index").bulk
  end

  test "rejects a bulk the engine has no table for" do
    bad = document
    bad["locations"].find { |place| place["name"] == "The Closet" }["items"].first["bulk"] = "featherweight"

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(bad).load! }

    assert_match(/A Private Index/, error.message)
    assert_match(/there is: light, handy, heavy, immovable/, error.message)
  end

  test "rejects a bulk on a thing in somebody's hands too" do
    bad = document
    bad["characters"].first["items"].first["bulk"] = "weightless"

    assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(bad).load! }
  end

  # WHETHER A THING BREAKS, on bulk's terms: absent is `sturdy`, which never
  # breaks, and a file that stops naming a fragility takes it off.
  test "loads an item's fragility and a room's surface, and defaults them to sturdy and nothing" do
    world = document
    closet = world["locations"].find { |place| place["name"] == "The Closet" }
    closet["items"].first["fragility"] = "brittle"
    closet["surface"] = "hard"

    story = WorldSeed::Loader.new(world).load!

    assert_equal "brittle", Item.in_story(story).templates.find_by(name: "A Private Index").fragility
    assert_equal Item::STURDY, Item.in_story(story).templates.find_by(name: "A Daybook").fragility
    assert_equal "hard", story.locations.find_by(name: "The Closet").surface
    assert_nil story.locations.find_by(name: "The Office").surface
  end

  test "re-seeding takes a fragility and a surface back off when the file drops them" do
    breaking = document
    closet = breaking["locations"].find { |place| place["name"] == "The Closet" }
    closet["items"].first["fragility"] = "fragile"
    closet["surface"] = "soft"
    WorldSeed::Loader.new(breaking).load!

    story = WorldSeed::Loader.new(document).load!

    assert_equal Item::STURDY, Item.in_story(story).templates.find_by(name: "A Private Index").fragility
    assert_nil story.locations.find_by(name: "The Closet").surface
  end

  # WHAT A THING IS MADE OF, on the same terms: absent is none, and a file
  # that stops naming a material takes it off.
  test "loads an item's material, defaults it to none, and takes it off when the file drops it" do
    world = document
    closet = world["locations"].find { |place| place["name"] == "The Closet" }
    closet["items"].first["material"] = "paper"

    story = WorldSeed::Loader.new(world).load!

    assert_equal "paper", Item.in_story(story).templates.find_by(name: "A Private Index").material
    assert_nil Item.in_story(story).templates.find_by(name: "A Daybook").material

    story = WorldSeed::Loader.new(document).load!

    assert_nil Item.in_story(story).templates.find_by(name: "A Private Index").material
  end

  test "rejects a material that is none of the list" do
    bad = document
    bad["characters"].first["items"].first["material"] = "porcelain"
    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(bad).load! }
    assert_match(/material: "porcelain".*there is: paper, cloth, rope/, error.message)
  end

  test "rejects a fragility or a surface the engine has no table for" do
    bad = document
    bad["characters"].first["items"].first["fragility"] = "porcelain"
    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(bad).load! }
    assert_match(/fragility: "porcelain".*there is: sturdy, fragile, brittle/, error.message)

    bad = document
    bad["locations"].first["surface"] = "mud"
    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(bad).load! }
    assert_match(/surface: "mud".*there is: hard, soft/, error.message)
  end

  test "rejects a file with the same item name twice" do
    twice = document
    twice["locations"].last["items"] = [ { "name" => "A Daybook", "description" => "The wrong one.", "properties" => "{}" } ]

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(twice).load! }

    assert_match(/one name to a re-seed/, error.message)
    assert_match(/A Daybook/, error.message)
  end

  test "rejects a file it does not understand" do
    error = assert_raises(WorldSeed::Loader::InvalidWorld) do
      WorldSeed::Loader.new(document.merge("format" => 99)).load!
    end

    assert_match(/unknown format 99/, error.message)
  end

  test "rejects a world with no single opening location" do
    without_opening = document
    without_opening["locations"].each { |location| location.delete("opening") }

    assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(without_opening).load! }
  end

  test "rejects a world whose opening location is a stub, because it cannot be played" do
    stub_opening = document
    stub_opening["locations"].first["detail_level"] = "stub"

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(stub_opening).load! }
    assert_match(/must be realized/, error.message)
  end

  test "rejects a connection to a location the file does not declare" do
    dangling = document
    dangling["connections"] << { "between" => [ "The Office", "The Roof" ], "distance" => "adjacent", "travel_method" => "walking" }

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(dangling).load! }
    assert_match(/The Roof/, error.message)
  end

  test "rejects a character whose race is not in this universe" do
    wrong_race = document
    wrong_race["characters"].first["race"] = "Elf"

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(wrong_race).load! }
    assert_match(/Elf/, error.message)
  end

  test "leaves nothing behind when a world fails half way through" do
    invalid = document
    invalid["connections"].first["distance"] = "a distance no fixed table has"

    assert_no_difference [ "Story.count", "Universe.count", "Location.count" ] do
      assert_raises(ActiveRecord::RecordInvalid) { WorldSeed::Loader.new(invalid).load! }
    end
  end

  # The one Scene that is world rather than progress. The seed carries it so the
  # player reads a narrated arrival on the first screen with no model call
  # behind it, and so somebody is standing in the opening room to talk to.
  test "loads the opening arrival with its cast" do
    story = WorldSeed::Loader.new(document).load!
    scene = story.opening_scene

    assert scene.present?
    assert scene.is_opening?
    assert_equal "The Office", scene.location.name
    assert_equal "You are still holding the stamp when the hallway goes quiet.", scene.description
    assert_equal [ "Vesper Aal" ], scene.characters.pluck(:fullname)
    assert_nil scene.previous_scene
  end

  # An opening arrival happens at the moment the story begins, and the world
  # already carries that moment. Restating it in the file would be a second
  # place to edit and a second place to drift.
  test "the opening arrival is stamped with the story's start time" do
    story = WorldSeed::Loader.new(document).load!

    assert_equal story.start_time, story.opening_scene.story_timestamp
  end

  # Seeding a world is not somebody standing in a room. See Scene and
  # PlaythroughsController#create.
  test "loading an opening arrival does not mark the opening room as visited" do
    story = WorldSeed::Loader.new(document).load!

    assert_nil story.opening_location.last_protagonist_visit
  end

  # This is the payoff, and it is the reason the opening arrival is world data
  # rather than something a playthrough invents: `characters_present` reads the
  # last scene in a location that recorded anyone, so a seeded world with a cast
  # in its opening scene has somebody to talk to on turn one. Without it the
  # answer is the protagonist alone and Playthrough::Classifier offers no one.
  test "a seeded world has somebody standing in the opening room" do
    story = WorldSeed::Loader.new(document).load!

    assert_equal [ "Vesper Aal" ],
                 Scene::Generator.characters_present(story.opening_location).map(&:fullname)
  end

  test "rejects a world with no opening arrival" do
    without = document
    without.delete("opening_scene")

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(without).load! }
    assert_match(/needs an `opening_scene`/, error.message)
  end

  test "rejects an opening arrival somewhere other than the opening location" do
    elsewhere = document
    elsewhere["opening_scene"]["location"] = "The Closet"

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(elsewhere).load! }
    assert_match(/the story opens in "The Office"/, error.message)
  end

  test "rejects an opening arrival casting somebody the file does not declare" do
    ghost = document
    ghost["opening_scene"]["characters"] << "Nobody At All"

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(ghost).load! }
    assert_match(/Nobody At All/, error.message)
  end

  # --- a world's own mechanics ---------------------------------------------

  test "loads a world's mechanics, and never a last_run_at" do
    story = WorldSeed::Loader.new(with_mechanic).load!
    mechanic = story.world_mechanics.sole

    assert_equal "The nightly rearrangement", mechanic.name
    assert_equal "shuffle_connections", mechanic.kind
    assert_equal "nightly", mechanic.cadence
    assert_match "Nocturna", mechanic.description
    assert_nil mechanic.last_run_at, "how far a mechanic has got is progress, not world"
  end

  test "loads which locations move" do
    story = WorldSeed::Loader.new(with_mechanic).load!

    assert_equal [ "The Closet", "The Office" ], story.locations.mobile.order(:name).pluck(:name)
    assert_equal [ "The Hallway" ], story.locations.anchored.pluck(:name)
  end

  test "a world with no mechanics loads, and moves not at all" do
    story = WorldSeed::Loader.new(document).load!

    assert_empty story.world_mechanics
    assert_empty story.locations.mobile
  end

  test "loading a mechanic twice updates rather than duplicates" do
    WorldSeed::Loader.new(with_mechanic).load!

    edited = with_mechanic
    edited["mechanics"].first["cadence"] = "weekly"

    assert_no_difference -> { WorldMechanic.count } do
      WorldSeed::Loader.new(edited).load!
    end

    assert_equal "weekly", Story.find_by(title: "A Seeded World").world_mechanics.sole.cadence
  end

  test "rejects a mechanic whose kind is not in the catalogue" do
    broken = with_mechanic
    broken["mechanics"].first["kind"] = "rain_frogs"

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(broken).load! }
    assert_match(/rain_frogs/, error.message)
  end

  test "rejects a mechanic whose cadence is not one of the cadences" do
    broken = with_mechanic
    broken["mechanics"].first["cadence"] = "fortnightly"

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(broken).load! }
    assert_match(/fortnightly/, error.message)
  end

  test "rejects a nameless mechanic, because the name is the key re-seeding matches on" do
    broken = with_mechanic
    broken["mechanics"].first.delete("name")

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(broken).load! }
    assert_match(/needs a `name`/, error.message)
  end

  test "rejects two mechanics with the same name" do
    broken = with_mechanic
    broken["mechanics"] << broken["mechanics"].first.dup

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(broken).load! }
    assert_match(/duplicate mechanic names/, error.message)
  end

  # THE HAND-EDIT THAT WOULD OTHERWISE PASS SILENTLY: a world that says it
  # rearranges itself every night, with nothing in it that can move. It loads,
  # it plays, and the thing it promises never happens.
  test "rejects a shuffle with nothing to shuffle" do
    broken = with_mechanic
    broken["locations"].each { |location| location.delete("mobile") }

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(broken).load! }
    assert_match(/0 connection\(s\)/, error.message)
    assert_match(/at least two/, error.message)
  end

  # One edge is not two: there is nothing for the endpoint to be swapped with, so
  # the shuffle would be a no-op every night.
  test "rejects a shuffle with only one edge out of the mobile part of the world" do
    broken = with_mechanic
    broken["locations"].detect { |location| location["name"] == "The Closet" }.delete("mobile")
    broken["connections"].reject! { |edge| edge["between"] == [ "The Office", "The Hallway" ] }

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(broken).load! }
    assert_match(/1 connection\(s\)/, error.message)
  end

  test "names the file it is complaining about" do
    error = assert_raises(WorldSeed::Loader::InvalidWorld) do
      WorldSeed::Loader.new(document.merge("format" => 0), source: "db/seeds/worlds/broken.yml").load!
    end

    assert_match(/broken\.yml/, error.message)
  end

  private

  # The same world with a hand-written mechanic: the office and the closet travel
  # together, the hallway is fixed ground, so both edges to the hallway are
  # shufflable.
  def with_mechanic
    edited = document
    edited["locations"].detect { |location| location["name"] == "The Office" }["mobile"] = true
    edited["locations"].detect { |location| location["name"] == "The Closet" }["mobile"] = true
    edited["connections"] << { "between" => [ "The Closet", "The Hallway" ], "distance" => "adjacent", "travel_method" => "walking" }
    edited["mechanics"] = [
      { "name" => "The nightly rearrangement", "kind" => "shuffle_connections", "cadence" => "nightly",
        "description" => "Nocturna floods the ward at midnight and the rooms come back in another order." }
    ]
    edited
  end

  # The same world with a building in it: a place carrying a FOOTPRINT and two
  # stub rooms placed inside it, which is the shape `Location::Interior` writes
  # and the only shape whose names the ENGINE goes on to rewrite
  # (`Location::RoomName`). The rooms tile the footprint side by side, so the
  # file is one `#validate_boxes_do_not_overlap!` accepts.
  def with_a_building
    edited = document
    edited["locations"] << { "name" => "The Rusted Anchor", "detail_level" => "stub",
                             "teaser" => "An inn at the end of the hallway.", "width" => 12, "depth" => 8 }
    edited["locations"] << { "name" => "The Rusted Anchor room 1", "detail_level" => "stub",
                             "teaser" => "A room of the inn.", "parent" => "The Rusted Anchor",
                             "x" => 0, "y" => 0, "z" => 0, "width" => 6, "depth" => 8 }
    edited["locations"] << { "name" => "The Rusted Anchor room 2", "detail_level" => "stub",
                             "teaser" => "The room beside it.", "parent" => "The Rusted Anchor",
                             "x" => 6, "y" => 0, "z" => 0, "width" => 6, "depth" => 8 }
    edited["connections"] << { "between" => [ "The Hallway", "The Rusted Anchor room 1" ],
                               "distance" => "adjacent", "travel_method" => "walking" }
    edited["connections"] << { "between" => [ "The Rusted Anchor room 1", "The Rusted Anchor room 2" ],
                               "distance" => "adjacent", "travel_method" => "walking" }
    edited
  end

  # The same building with ONE room, called whatever the caller says: the shape
  # the box-pass tests below edit, where the room's name is the variable and
  # everything else about the building is held still.
  def a_building_with_one_room(name)
    edited = document
    edited["locations"] << { "name" => "The Rusted Anchor", "detail_level" => "stub",
                             "teaser" => "An inn at the end of the hallway.", "width" => 12, "depth" => 8 }
    edited["locations"] << { "name" => name, "detail_level" => "stub",
                             "teaser" => "Down a step from the hallway.", "parent" => "The Rusted Anchor",
                             "x" => 0, "y" => 0, "z" => 0, "width" => 6, "depth" => 8 }
    edited["connections"] << { "between" => [ "The Hallway", name ],
                               "distance" => "adjacent", "travel_method" => "walking" }
    edited
  end

  # --- re-seeding a world somebody has played --------------------------------
  #
  # THE DEFECT THESE PIN. `WorldSeed::Loader` adds and never reconciled, so
  # re-seeding a played world could leave it with two of something: two rooms
  # because the file's name for one had been edited, two items for the same
  # reason, and a second doorway off every mobile room because the world's own
  # nightly shuffle had moved the first one. See the class header.

  test "a room the file renamed is the same room, renamed" do
    story = WorldSeed::Loader.new(document).load!
    closet = story.locations.find_by(name: "The Closet")
    closet.update!(last_protagonist_visit: story.start_time)

    renamed = document
    renamed["locations"].detect { |row| row["name"] == "The Closet" }["name"] = "Closet"
    renamed["connections"].each { |row| row["between"] = row["between"].map { |name| name == "The Closet" ? "Closet" : name } }
    renamed["characters"].each { |row| row["location"] = "Closet" if row["location"] == "The Closet" }
    loader = WorldSeed::Loader.new(renamed)

    assert_no_difference [ "Location.count", "LocationConnection.count" ] do
      loader.load!
    end

    assert_equal "Closet", closet.reload.name
    assert_equal story.start_time, closet.last_protagonist_visit, "the row kept everything hanging off it"
    assert_equal [ "The Office" ], closet.exits.pluck(:name)
    assert_match(/renamed rather than a second location created beside it/, loader.reconciled.join("\n"))
  end

  test "an item the file renamed is the same item, renamed" do
    story = WorldSeed::Loader.new(document).load!
    index = Item.in_story(story).find_by(name: "A Private Index")

    renamed = document
    renamed["locations"].detect { |row| row["name"] == "The Closet" }["items"].first["name"] = "a PRIVATE index"
    loader = WorldSeed::Loader.new(renamed)

    assert_no_difference -> { Item.count } do
      loader.load!
    end

    assert_equal "a PRIVATE index", index.reload.name
    assert_equal story.locations.find_by(name: "The Closet"), index.location
    assert_match(/renamed rather than a second item created beside it/, loader.reconciled.join("\n"))
  end

  # A ROOM THE ENGINE RENAMED, WHICH IS THE HALF NO WRITTEN NAME CAN REACH.
  # `Location::RoomName` names a room of a laid-out place the first time
  # somebody walks into it, so a stub the file declares as
  # `The Rusted Anchor room 1` is a row called `the counting room` by the time
  # the file is loaded over it again -- and *"the counting room"* is not
  # *"The Rusted Anchor room 1"* to either written-name pass. Before
  # `WorldSeed.find_location` read the place and the box, this load wrote a
  # SECOND room at the same coordinates of the same place: the row
  # `Story::Doctor#duplicate_locations` exists to report, with the player's
  # doorways hanging off one of them and the file's teaser on the other.
  # AND IT KEEPS THE NAME THE ENGINE GAVE IT, because a placeholder is
  # PROVISIONAL: a file still carrying `The Rusted Anchor room 1` is carrying
  # the number `Location::Interior` wrote before anybody walked in, not
  # asserting what the room is called. Writing it back would undo the naming for
  # good -- `Location::Generator#realize!` returns a realized room untouched, so
  # nothing would ever propose a name for it again and the player would read
  # *"You are in The Rusted Anchor room 1 of The Rusted Anchor"* for the rest of
  # the game.
  test "a room the engine renamed is the same room, and keeps the name it was given" do
    story = WorldSeed::Loader.new(with_a_building).load!
    room = story.locations.find_by(name: "The Rusted Anchor room 1")
    room.update!(last_protagonist_visit: story.start_time)
    create(:playthrough, story: story, current_location: room)
    # WHAT REALIZATION DOES TO IT, and the only thing about this world that has
    # changed: `Location::RoomName#accept` took a name and the row kept its id.
    room.update!(name: "the counting room")
    loader = WorldSeed::Loader.new(with_a_building)

    assert_no_difference [ "Location.count", "LocationConnection.count" ] do
      loader.load!
    end

    assert_equal "the counting room", room.reload.name, "the file's provisional number does not overwrite a name"
    assert_equal story.start_time, room.last_protagonist_visit, "the row kept everything hanging off it"
    assert_equal [ "The Hallway", "The Rusted Anchor room 2" ], room.exits.pluck(:name).sort
    assert_equal story.locations.find_by(name: "The Rusted Anchor"), room.parent_location
    assert_match(/kept the name it has/, loader.reconciled.join("\n"))
    assert_empty loader.warnings
  end

  # AND THE FILE'S SPELLING STILL WINS WHEN THE FILE IS ASSERTING A NAME, which
  # is the other direction of the same reader and the loader's standing rule: an
  # author who names a room in the world file names it, and the row the engine
  # numbered takes that name.
  test "a room the file names is renamed even though the row carries the engine's number" do
    story = WorldSeed::Loader.new(with_a_building).load!
    room = story.locations.find_by(name: "The Rusted Anchor room 1")
    create(:playthrough, story: story, current_location: room)
    named = with_a_building
    named["locations"].detect { |row| row["name"] == "The Rusted Anchor room 1" }["name"] = "the counting room"
    named["connections"].each do |row|
      row["between"] = row["between"].map { |value| value == "The Rusted Anchor room 1" ? "the counting room" : value }
    end
    loader = WorldSeed::Loader.new(named)

    assert_no_difference [ "Location.count", "LocationConnection.count" ] do
      loader.load!
    end

    assert_equal "the counting room", room.reload.name
    assert_match(/renamed rather than a second location created beside it/, loader.reconciled.join("\n"))
  end

  # A ROOM THAT MOVED AND A NEW ROOM IN THE BOX IT VACATED, which is the one
  # edit the box pass has to be held away from -- and the reason is DOCUMENT
  # ORDER rather than any one wrong answer. `#load_locations!` walks the file in
  # order and saves each row before the next lookup, so whichever of the pair is
  # declared FIRST reaches the box pass while the played row is still sitting at
  # its old coordinates. Matching there hands that row -- its prose, its
  # history, its doorways -- to the new room's declaration; declaring the two
  # the other way round gives the right answer. Nothing in the format says the
  # order is meaningful, so an answer that turns on it is a wrong answer even
  # when it happens to come out right.
  #
  # THE RULE THAT COVERS THE CLASS: a row is identified by its coordinates only
  # where the document does not otherwise account for it
  # (`WorldSeed.find_location`). Here the moved room is declared, so its row is
  # spoken for and the box match is declined whichever order the pair appears
  # in -- one moved room and one new one, which is what the edit says.
  #
  # ALL THREE POLARITIES AND BOTH ORDERS. Each of the three was found on its own
  # and each was the same edit with the names changed, which is why the table is
  # a table: the guard was narrowed twice on the NAMES before the rule became
  # "is this row already spoken for", and a polarity is not what decides this.
  [ [ "neither name is a number", "The Cellar", "The Pantry" ],
    [ "both names are numbers", "The Rusted Anchor room 1", "The Rusted Anchor room 3" ],
    [ "only the file's new name is a number", "The Cellar", "The Rusted Anchor room 3" ] ].each do |shape, played, arrival|
    [ true, false ].each do |arrival_first|
      test "a moved room keeps its own row when #{shape}, #{arrival_first ? "the new room declared first" : "the moved room declared first"}" do
        story = WorldSeed::Loader.new(a_building_with_one_room(played)).load!
        room = story.locations.find_by(name: played)
        room.update!(description: "Barrels to the ceiling.", last_protagonist_visit: story.start_time)
        create(:playthrough, story: story, current_location: room)
        doorways = room.exits.pluck(:name).sort

        # THE FILE MOVES THE PLAYED ROOM TO THE STOREY ABOVE and declares a new
        # room in the box it came out of, with a doorway of its own. A storey is
        # its own plane, so `#validate_boxes_do_not_overlap!` accepts the file.
        edited = a_building_with_one_room(played)
        edited["locations"].detect { |row| row["name"] == played }.merge!("z" => 1)
        declaration = { "name" => arrival, "detail_level" => "stub", "teaser" => "Shelves.",
                        "parent" => "The Rusted Anchor", "x" => 0, "y" => 0, "z" => 0,
                        "width" => 6, "depth" => 8 }
        edited["connections"] << { "between" => [ "The Hallway", arrival ],
                                   "distance" => "adjacent", "travel_method" => "walking" }
        # THE ONE THING THAT DIFFERS BETWEEN THE TWO RUNS.
        arrival_first ? edited["locations"].insert(0, declaration) : edited["locations"] << declaration

        WorldSeed::Loader.new(edited).load!
        arrived = story.locations.find_by(name: arrival)

        # THE FILE'S OTHER ROOM HAS TO EXIST, and it is asserted first because
        # the failure this closes LOSES it: the played row was claimed under the
        # new room's name, so nothing was ever created for the new room and
        # `note_creation` never fired.
        assert_not_nil arrived, "the file declares this room and the load has to give it a row of its own"
        assert_not_equal room.id, arrived.id, "the new room is not the played row under another name"
        assert_equal played, room.reload.name, "the played row is still the room it was"
        assert_equal "Barrels to the ceiling.", room.description, "the played row kept its prose"
        assert_equal story.start_time, room.last_protagonist_visit, "the played row kept its history"
        assert_equal doorways, room.exits.pluck(:name).sort, "the played row kept its own doorways"
        assert_equal 1, room.z, "the file moved this room, so the row moved"
        assert_equal [ "The Hallway" ], arrived.exits.pluck(:name),
                     "the doorway the file declares to the new room belongs to the new room"
      end
    end
  end

  # AND THE ROW THE FILE NAMES NOWHERE IS STILL RECOGNIZED, which is the job the
  # box pass exists for and the thing all of the above must not cost. The file
  # still carries the number `Location::Interior` wrote; the row carries the
  # name `Location::RoomName` gave it when somebody walked in, and that name
  # appears nowhere in the document -- so no declaration is competing for the
  # row and its coordinates are the only evidence of identity there is.
  test "a room the engine renamed is still recognized by its box" do
    story = WorldSeed::Loader.new(a_building_with_one_room("The Rusted Anchor room 1")).load!
    room = story.locations.find_by(name: "The Rusted Anchor room 1")
    create(:playthrough, story: story, current_location: room)
    room.update!(name: "the counting room")

    assert_no_difference -> { Location.count } do
      WorldSeed::Loader.new(a_building_with_one_room("The Rusted Anchor room 1")).load!
    end

    assert_equal "the counting room", room.reload.name, "a provisional number does not overwrite a name"
  end

  # AND A ROOM THE ENGINE NAMED AND THE AUTHOR THEN RENAMED IS STILL ONE ROOM.
  # The file declared a numbered stub, a player walked in and the engine named
  # the row `the counting room`, and then the author hand-edited the file to
  # call that room `The Cellar` -- ordinary authoring, and what a polished
  # `rake game:export` of a played world looks like. Neither name is
  # provisional, neither written-name pass matches, and the load used to write
  # a SECOND room at the same parent and the same box. The box pairs the one
  # declaration with no row against the one row with no declaration, and the
  # file's spelling wins because it is a name somebody wrote.
  test "a room the engine named and the file then renamed by hand is the same room, renamed" do
    story = WorldSeed::Loader.new(a_building_with_one_room("The Rusted Anchor room 1")).load!
    room = story.locations.find_by(name: "The Rusted Anchor room 1")
    room.update!(last_protagonist_visit: story.start_time)
    create(:playthrough, story: story, current_location: room)
    room.update!(name: "the counting room")
    loader = WorldSeed::Loader.new(a_building_with_one_room("The Cellar"))

    assert_no_difference [ "Location.count", "LocationConnection.count" ] do
      loader.load!
    end

    assert_equal "The Cellar", room.reload.name, "the file's hand-written name wins"
    assert_equal story.start_time, room.last_protagonist_visit, "the row kept everything hanging off it"
    assert_equal [ "The Hallway" ], room.exits.pluck(:name)
    assert_match(/"the counting room" is "The Cellar" in the file, so the row was renamed/, loader.reconciled.join("\n"))
    assert_empty loader.warnings

    codes = Story::Doctor.new(story.reload).findings.map(&:code)
    assert_not_includes codes, :duplicate_locations
    assert_not_includes codes, :overlapping_sibling_locations
  end

  # AND THE BOX IS READ ONLY WHEN THE PAIR IS ONE TO ONE. A database already
  # holding two rooms the file never names in the one box is one the doctor
  # reports, and choosing between them by id would be a guess about which one
  # the file means -- so the load recognizes neither, creates the file's room
  # and says so.
  test "a box holding two rooms the file never names identifies neither" do
    story = WorldSeed::Loader.new(a_building_with_one_room("The Rusted Anchor room 1")).load!
    room = story.locations.find_by(name: "The Rusted Anchor room 1")
    create(:playthrough, story: story, current_location: room)
    room.update!(name: "the counting room")
    other = room.dup
    other.update!(name: "the tally room")
    loader = WorldSeed::Loader.new(a_building_with_one_room("The Cellar"))

    assert_difference -> { Location.count }, 1 do
      loader.load!
    end

    assert_equal "the counting room", room.reload.name
    assert_equal "the tally room", other.reload.name
    assert_match(/created location "The Cellar"/, loader.warnings.join("\n"))
  end

  # AND THE LOAD LEAVES THE DOCTOR NOTHING TO REPORT, which is the acceptance
  # said the other way round: the defect was not that a name went missing, it
  # was that re-seeding a played building wrote the duplicate row the doctor
  # exists to find.
  test "re-seeding a building the engine renamed a room in creates no duplicate to report" do
    story = WorldSeed::Loader.new(with_a_building).load!
    story.locations.find_by(name: "The Rusted Anchor room 1").update!(name: "the counting room")
    WorldSeed::Loader.new(with_a_building).load!

    codes = Story::Doctor.new(story.reload).findings.map(&:code)

    assert_not_includes codes, :duplicate_locations
    assert_not_includes codes, :overlapping_sibling_locations
  end

  # A rename `WorldSeed.natural_key` cannot see is, to any loader, a row that
  # does not exist yet -- so it is created, and SAID OUT LOUD rather than
  # resolved: nothing in the file says which room it replaced.
  test "a rename nothing can recognize is created and warned about" do
    story = WorldSeed::Loader.new(document).load!
    create(:playthrough, story: story, current_location: story.opening_location)

    renamed = document
    renamed["locations"].detect { |row| row["name"] == "The Closet" }["name"] = "The Broom Cupboard"
    renamed["connections"].each { |row| row["between"] = row["between"].map { |name| name == "The Closet" ? "The Broom Cupboard" : name } }
    renamed["characters"].each { |row| row["location"] = "The Broom Cupboard" if row["location"] == "The Closet" }
    loader = WorldSeed::Loader.new(renamed)

    assert_difference -> { Location.count }, 1 do
      loader.load!
    end

    assert_match(/created location "The Broom Cupboard"/, loader.warnings.join("\n"))
    assert_match(/rake game:doctor/, loader.warnings.join("\n"))
  end

  test "a first seed warns about nothing at all" do
    loader = WorldSeed::Loader.new(document)
    loader.load!

    assert_empty loader.warnings
    assert_empty loader.reconciled
  end

  test "a world nobody has played is not warned about" do
    WorldSeed::Loader.new(document).load!

    renamed = document
    renamed["locations"] << { "name" => "The Yard", "detail_level" => "stub", "teaser" => "Rain off the levee." }
    renamed["connections"] << { "between" => [ "The Office", "The Yard" ], "distance" => "adjacent", "travel_method" => "walking" }
    loader = WorldSeed::Loader.new(renamed)
    loader.load!

    assert_empty loader.warnings, "a world with no playthroughs and no turns can be dropped and rebuilt"
  end

  test "a doorway that is genuinely missing is still written" do
    story = WorldSeed::Loader.new(with_shuffle).load!
    mechanic = story.world_mechanics.sole
    mechanic.update!(last_run_at: story.start_time + 1.day)
    closet = story.locations.find_by(name: "The Closet")
    yard = story.locations.find_by(name: "The Yard")
    LocationConnection.where(location: closet, connected_location: yard)
                      .or(LocationConnection.where(location: yard, connected_location: closet)).destroy_all

    assert_difference -> { LocationConnection.count }, 2 do
      WorldSeed::Loader.new(with_shuffle).load!
    end
  end

  # --- what the file's own shape has to be -----------------------------------

  test "rejects a file whose rooms are one room to a re-seed" do
    twice = document
    twice["locations"].detect { |row| row["name"] == "The Closet" }["name"] = "Closet"
    twice["connections"].each { |row| row["between"] = row["between"].map { |name| name == "The Closet" ? "Closet" : name } }
    twice["characters"].each { |row| row["location"] = "Closet" if row["location"] == "The Closet" }
    twice["locations"] << { "name" => "The Closet", "detail_level" => "stub", "teaser" => "The other one." }
    twice["connections"] << { "between" => [ "The Office", "The Closet" ], "distance" => "adjacent", "travel_method" => "walking" }

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(twice).load! }
    assert_match(/one name to a re-seed/, error.message)
    assert_match(/Closet \/ The Closet|The Closet \/ Closet/, error.message)
  end

  # PR 85's documented authoring rule, made a rule the loader keeps: two
  # shufflable edges off ONE mobile room are permuted among themselves, which
  # leaves the room opening onto the same places, which the mechanic refuses as
  # a no-op. Such a world loads, validates, plays, and never moves.
  test "rejects a shuffle whose edges all hang off one mobile location" do
    broken = document
    broken["locations"].detect { |row| row["name"] == "The Office" }["mobile"] = true
    broken["mechanics"] = [ { "name" => "The nightly rearrangement", "kind" => "shuffle_connections",
                              "cadence" => "nightly", "description" => "The ward comes back in another order." } ]

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(broken).load! }
    assert_match(/hangs off the same `mobile: true` location/, error.message)
    assert_match(/at least two mobile locations/, error.message)
  end

  # The world the shuffle can actually move: two mobile rooms with one doorway
  # each into two DIFFERENT anchored places, so there is an arrangement that
  # changes which places end up joined.
  def with_shuffle
    edited = document
    edited["locations"].detect { |row| row["name"] == "The Office" }["mobile"] = true
    edited["locations"].detect { |row| row["name"] == "The Closet" }["mobile"] = true
    edited["locations"] << { "name" => "The Yard", "detail_level" => "stub", "teaser" => "Rain off the levee." }
    edited["connections"] << { "between" => [ "The Closet", "The Yard" ], "distance" => "adjacent", "travel_method" => "walking" }
    edited["mechanics"] = [
      { "name" => "The nightly rearrangement", "kind" => "shuffle_connections", "cadence" => "nightly",
        "description" => "Nocturna floods the ward at midnight and the rooms come back in another order." }
    ]
    edited
  end

  # Every doorway in the story as unordered name pairs, so the two rows a
  # connection is stored as read as the one door they are.
  def doorways(story)
    LocationConnection.joins(:location).where(locations: { story_id: story.id })
                      .includes(:location, :connected_location)
                      .map { |row| [ row.location.name, row.connected_location.name ].sort }
                      .uniq.sort
  end

  # --- where the file puts people -------------------------------------------

  # `characters[].location` is the closed set `talk` resolves against, written
  # by the file. Without it a seeded world's cast exists nowhere and can only be
  # spoken to in whatever room the opening arrival's cast happened to name.
  test "a character is placed where the file says they stand" do
    story = WorldSeed::Loader.new(document).load!
    closet = story.locations.find_by(name: "The Closet")

    assert_equal [ "Corbel Ashe" ], Character.present_in(closet).pluck(:fullname)
    assert_equal closet, story.characters.find_by(fullname: "Corbel Ashe").location
  end

  # Nowhere is a real state and the file is allowed to mean it: `The Unrecorded
  # Hour` leaves Perrin Lasco nowhere because that world is about him having
  # been removed from it.
  test "a character the file does not place stays nowhere" do
    story = WorldSeed::Loader.new(document).load!

    assert_predicate story.characters.find_by(fullname: "Vesper Aal"), :nowhere?
  end

  # `absent: true` IS THE FILE SAYING IT MEANT NOWHERE. Without it, nowhere is
  # reported by `rake game:doctor` as somebody nobody can speak to -- which is
  # right for a character nobody placed and wrong for `The Unrecorded Hour`,
  # whose premise is that Perrin Lasco has been removed from the world.
  test "a character the file marks absent is nowhere on purpose" do
    marked = document
    marked["characters"].last.delete("location")
    marked["characters"].last["absent"] = true

    story = WorldSeed::Loader.new(marked).load!
    corbel = story.characters.find_by(fullname: "Corbel Ashe")

    assert_predicate corbel, :deliberately_absent?
    assert_predicate corbel, :absent?
    assert_nil corbel.location
  end

  # A missing key still means "nobody has said where they are", which is the
  # state the doctor reports. The marker is the only thing that means the other
  # one, so a file that does not carry it does not assert it.
  test "a character the file leaves unmarked is not absent on purpose" do
    story = WorldSeed::Loader.new(document).load!

    assert_not_predicate story.characters.find_by(fullname: "Vesper Aal"), :deliberately_absent?
  end

  # BOTH DIRECTIONS, on the same "the file re-asserts itself over a played
  # world" rule the placements, the connections and the items follow: deleting
  # the marker from the file and re-seeding takes it off the record.
  test "re-seeding without the marker clears it" do
    marked = document
    marked["characters"].last.delete("location")
    marked["characters"].last["absent"] = true
    story = WorldSeed::Loader.new(marked).load!
    corbel = story.characters.find_by(fullname: "Corbel Ashe")
    assert_predicate corbel, :deliberately_absent?

    WorldSeed::Loader.new(document).load!

    assert_not_predicate corbel.reload, :deliberately_absent?
    assert_equal "The Closet", corbel.location.name
  end

  # Re-seeding re-asserts the absence too, for the same reason it re-asserts a
  # placement: the file is the decision.
  test "re-seeding puts a character the file marks absent back to nowhere" do
    marked = document
    marked["characters"].last.delete("location")
    marked["characters"].last["absent"] = true
    story = WorldSeed::Loader.new(marked).load!
    corbel = story.characters.find_by(fullname: "Corbel Ashe")
    corbel.move_to!(story.locations.find_by(name: "The Hallway"))

    WorldSeed::Loader.new(marked).load!

    assert_predicate corbel.reload, :absent?
  end

  # A file that means both things at once, and the record cannot hold both: the
  # marker says nobody may be offered this person to talk to and the location
  # says they are in that room's closed set.
  test "rejects a character the file marks absent and also places" do
    contradictory = document
    contradictory["characters"].last["absent"] = true

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(contradictory).load! }
    assert_match(/Corbel Ashe.*`absent: true` and also placed in "The Closet"/, error.message)
  end

  # An item is matched on (story, name) and not on its owner precisely because
  # it moves; a character's whereabouts is re-asserted for the same reason. The
  # file is the decision, so re-seeding puts a played world's cast back.
  test "re-seeding puts a character back where the file says" do
    story = WorldSeed::Loader.new(document).load!
    corbel = story.characters.find_by(fullname: "Corbel Ashe")
    corbel.move_to!(story.locations.find_by(name: "The Hallway"))

    WorldSeed::Loader.new(document).load!

    assert_equal "The Closet", corbel.reload.location.name
  end

  # The one mistake this key can make is otherwise silent: the character loads
  # standing nowhere and the room they were meant to be in is empty.
  test "a character placed in a room the file does not declare is refused" do
    misplaced = document
    misplaced["characters"].last["location"] = "The Boiler Room"

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(misplaced).load! }
    assert_match(/Corbel Ashe.*placed in "The Boiler Room"/, error.message)
  end

  # ------------------------------------------------------------------------
  # A WORLD THAT HURTS YOU FOR WALKING AROUND IT. Both columns on both tables
  # are the world's, so a file is the only thing that writes one -- which makes
  # the file the only place the mistakes can be made and this the place to name
  # them.

  test "a room's hazard loads onto the room" do
    hazardous = document
    hazardous["locations"].last.merge!("hazard" => "unlit", "hazard_die" => 6)

    WorldSeed::Loader.new(hazardous).load!

    room = Story.find_by(title: "A Seeded World").locations.find_by(name: "The Hallway")
    assert_equal "unlit", room.hazard
    assert_equal 6, room.hazard_die
  end

  # WRITTEN IN BOTH DIRECTIONS ON EVERY LOAD, which is `danger`'s rule one key
  # over and is here for its reason: a stale hazard the file no longer declares
  # would go on costing players hit points with no way to undo it from the file.
  test "re-seeding without the key takes a hazard back off" do
    hazardous = document
    hazardous["locations"].last.merge!("hazard" => "unlit", "hazard_die" => 6)
    WorldSeed::Loader.new(hazardous).load!

    WorldSeed::Loader.new(document).load!

    room = Story.find_by(title: "A Seeded World").locations.find_by(name: "The Hallway")
    assert_nil room.hazard
    assert_nil room.hazard_die
  end

  # THE ONE PIECE OF NEW SEED-FORMAT SHAPE THE WHOLE DESIGN NEEDS. `between:` is
  # an unordered pair, so `hazard_from:` is the only way a file can say which of
  # the two directions costs something -- and the loader puts it on that ONE row.
  test "a doorway's hazard lands on the one direction the file names" do
    hazardous = document
    hazardous["connections"].first.merge!("hazard" => "drop", "hazard_die" => 4,
                                          "hazard_from" => "The Office")

    WorldSeed::Loader.new(hazardous).load!

    story = Story.find_by(title: "A Seeded World")
    office = story.locations.find_by(name: "The Office")
    closet = story.locations.find_by(name: "The Closet")

    assert_equal "drop", LocationConnection.walked(office, closet).hazard
    assert_nil LocationConnection.walked(closet, office).hazard
    assert_includes closet.exits, office, "a one-way hazard is not a one-way exit"
  end

  test "re-seeding the other way round moves the hazard rather than adding a second" do
    hazardous = document
    hazardous["connections"].first.merge!("hazard" => "drop", "hazard_die" => 4,
                                          "hazard_from" => "The Office")
    WorldSeed::Loader.new(hazardous).load!

    turned = document
    turned["connections"].first.merge!("hazard" => "drop", "hazard_die" => 4,
                                        "hazard_from" => "The Closet")
    WorldSeed::Loader.new(turned).load!

    story = Story.find_by(title: "A Seeded World")
    office = story.locations.find_by(name: "The Office")
    closet = story.locations.find_by(name: "The Closet")

    assert_nil LocationConnection.walked(office, closet).hazard
    assert_equal "drop", LocationConnection.walked(closet, office).hazard
  end

  # A FALL TAKES NO DIE: the storeys it drops and the world's gravity are its
  # dice, so the row carries the key alone and the world carries the gravity.
  test "a world's gravity and a doorway's fall load, and the fall has no die" do
    falling = document
    falling["universe"]["gravity"] = "heavy"
    falling["connections"].first.merge!("hazard" => "fall", "hazard_from" => "The Office")

    WorldSeed::Loader.new(falling).load!

    story = Story.find_by(title: "A Seeded World")
    office = story.locations.find_by(name: "The Office")
    closet = story.locations.find_by(name: "The Closet")
    edge = LocationConnection.walked(office, closet)
    assert_equal "heavy", story.universe.gravity
    assert_equal "fall", edge.hazard
    assert_nil edge.hazard_die
    assert_nil LocationConnection.walked(closet, office).hazard
  end

  test "re-seeding without a gravity takes it back off" do
    falling = document
    falling["universe"]["gravity"] = "light"
    WorldSeed::Loader.new(falling).load!

    WorldSeed::Loader.new(document).load!

    assert_nil Story.find_by(title: "A Seeded World").universe.gravity
  end

  test "a world's technology level loads, and re-seeding without one takes it back off" do
    tooled = document
    tooled["universe"]["technology_level"] = "hand"
    WorldSeed::Loader.new(tooled).load!

    assert_equal "hand", Story.find_by(title: "A Seeded World").universe.technology_level

    WorldSeed::Loader.new(document).load!

    assert_nil Story.find_by(title: "A Seeded World").universe.technology_level
  end

  test "a technology level the kits do not list is refused by name" do
    broken = document
    broken["universe"]["technology_level"] = "steam"

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(broken).load! }
    assert_includes error.message, "technology_level: \"steam\""
    assert_includes error.message, "hand, print, power, space"
  end

  test "a gravity the engine has no dice for is refused by name" do
    broken = document
    broken["universe"]["gravity"] = "sideways"

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(broken).load! }
    assert_match(/gravity: "sideways".*light, ordinary, heavy/, error.message)
  end

  test "a fall with a die is refused by name" do
    broken = document
    broken["connections"].first.merge!("hazard" => "fall", "hazard_die" => 6, "hazard_from" => "The Office")

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(broken).load! }
    assert_match(/The Office <-> The Closet.*hazard: fall.*takes no die/, error.message)
  end

  test "a room hazard the catalogue has no entry for is refused by name" do
    broken = document
    broken["locations"].last.merge!("hazard" => "haunted", "hazard_die" => 4)

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(broken).load! }
    assert_match(/The Hallway.*hazard: "haunted"/, error.message)
  end

  test "a doorway hazard the catalogue has no entry for is refused by name" do
    broken = document
    broken["connections"].first.merge!("hazard" => "flooded", "hazard_die" => 4,
                                        "hazard_from" => "The Office")

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(broken).load! }
    assert_match(/The Office <-> The Closet.*hazard: "flooded"/, error.message)
  end

  # HALF A HAZARD IS THE SILENT MISTAKE: the file looks as though it said
  # something and the room is simply not hazardous.
  test "a hazard with no die is refused by name" do
    broken = document
    broken["locations"].last["hazard"] = "unlit"

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(broken).load! }
    assert_match(/hazard_die: nil/, error.message)
  end

  test "a die the engine does not throw is refused" do
    broken = document
    broken["locations"].last.merge!("hazard" => "unlit", "hazard_die" => 7)

    assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(broken).load! }
  end

  test "a doorway hazard with no direction is refused" do
    broken = document
    broken["connections"].first.merge!("hazard" => "drop", "hazard_die" => 4)

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(broken).load! }
    assert_match(/no `hazard_from`/, error.message)
  end

  test "a hazard_from naming a room that is not one of the edge's own ends is refused" do
    broken = document
    broken["connections"].first.merge!("hazard" => "drop", "hazard_die" => 4,
                                        "hazard_from" => "The Hallway")

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(broken).load! }
    assert_match(/not one of its own/, error.message)
  end

  # --- an interior, which a file may declare and the three seeded worlds do not

  # THE CHECKED-IN FIXTURE, and the only world in the repository with an
  # interior. It is here rather than in `db/seeds/worlds/` on purpose:
  # `db/seeds.rb` loads every file in that directory, and the captain's fourth
  # ruling of 2026-09-06 leaves the three seeded worlds flat.
  def interior_document
    WorldSeed.parse(File.read(Rails.root.join("test/fixtures/files/a-world-with-an-interior.yml")))
  end

  # A file may put a room after the place that contains it or before it; the
  # loader wires containment in a second pass so neither ordering matters. This
  # fixture declares the taproom BEFORE the Anchor, which is the harder way
  # round and the reason the pass exists.
  test "loads a two-room interior, with the parent declared after its first room" do
    story = WorldSeed::Loader.new(interior_document).load!
    anchor = story.locations.find_by(name: "The Rusted Anchor")
    taproom = story.locations.find_by(name: "The Taproom")
    back = story.locations.find_by(name: "The Back Room")

    assert_equal anchor, taproom.parent_location
    assert_equal anchor, back.parent_location
    assert_equal [ "The Back Room", "The Taproom" ], anchor.child_locations.order(:name).pluck(:name)
  end

  # THE OUTERMOST PLACE CARRIES AN EXTENT AND NO POSITION -- the second whole
  # shape, and the one that makes an interior possible at all.
  test "the place at the top of an interior loads as a footprint" do
    story = WorldSeed::Loader.new(interior_document).load!
    anchor = story.locations.find_by(name: "The Rusted Anchor")

    assert_predicate anchor, :interior?
    assert_not anchor.placed?
    assert_equal [ 12, 8 ], [ anchor.width, anchor.depth ]
  end

  test "the rooms inside it load with all five numbers" do
    story = WorldSeed::Loader.new(interior_document).load!

    assert_equal Location::Box.new(x: 0, y: 0, z: 0, width: 7, depth: 8),
                 story.locations.find_by(name: "The Taproom").box
    assert_equal Location::Box.new(x: 7, y: 0, z: 0, width: 5, depth: 8),
                 story.locations.find_by(name: "The Back Room").box
  end

  test "a location the file lays out nothing for loads with no geometry at all" do
    story = WorldSeed::Loader.new(interior_document).load!
    road = story.locations.find_by(name: "The Harbour Road")

    assert_nil road.parent_location
    assert_not road.interior?
    assert_equal :none, Location::Box.shape(road)
  end

  # BUT FOR THE ARC, which this fixture world does not have -- a world with none
  # is warned that nothing can end it (`no_arc`), and this test is about the
  # interior. Nor for the place outside the building, which has no layout of
  # its own (`room_without_a_layout`).
  test "the fixture world is healthy" do
    story = WorldSeed::Loader.new(interior_document).load!
    findings = Story::Doctor.new(story).findings.reject { |finding| %i[no_arc room_without_a_layout].include?(finding.code) }

    assert_empty findings, findings.map(&:message).join("; ")
  end

  # BOTH DIRECTIONS, like `danger` and `hazard`: taking the keys out of a file
  # and re-seeding has to take the room back out of the building, or a world
  # could be laid out once and never un-laid-out from the file.
  test "deleting the geometry keys and re-seeding takes the rooms back out of the building" do
    WorldSeed::Loader.new(interior_document).load!

    flattened = interior_document
    flattened["locations"].each { |row| row.delete("parent") }
    flattened["locations"].each { |row| Location::Box::COLUMNS.each { |column| row.delete(column) } }
    # AND WHAT WAS STANDING IN THE ROOMS GOES WITH THEM, because a position is
    # read in the plane the room's box opens and a room with no box opens none
    # (`WorldSeed::Loader#validate_positions!`). The loader REFUSES such a file
    # rather than tidying it, which is this class's rule everywhere else too --
    # so flattening a world is flattening its contents as well.
    unplace(flattened)
    story = WorldSeed::Loader.new(flattened).load!

    assert_equal [ nil ], story.locations.pluck(:parent_location_id).uniq
    assert_empty story.locations.with_a_footprint
  end

  # --- what a file may not say about a layout --------------------------------

  def laid_out(**overrides)
    world = document
    world["locations"] << { "name" => "The Rusted Anchor", "detail_level" => "stub",
                            "teaser" => "Shutters down.", "width" => 12, "depth" => 8 }
    world["locations"].first.merge!({ "parent" => "The Rusted Anchor",
                                      "x" => 0, "y" => 0, "z" => 0, "width" => 7, "depth" => 8 }
                                      .merge(overrides.transform_keys(&:to_s)))
    world
  end

  test "a file that carries part of a box is refused, naming the room" do
    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(laid_out(depth: nil)).load! }

    assert_match(/The Office/, error.message)
    assert_match(/neither a footprint/, error.message)
  end

  test "a file that gives a room a position off the origin and no parent is refused" do
    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(laid_out(parent: nil, x: 2)).load! }

    assert_match(/has a position off the origin and is inside nothing/, error.message)
  end

  # A ROOM THAT STANDS ON ITS OWN is its own plane, and its box sits at that
  # plane's origin -- so two of them at 0, 0 on storey 0 are not an overlap.
  test "a file that boxes rooms inside nothing at the origin loads, and they are never compared" do
    world = document
    world["locations"].first(2).each { |row| row.merge!("x" => 0, "y" => 0, "z" => 0, "width" => 7, "depth" => 8) }

    story = WorldSeed::Loader.new(world).load!
    rooms = story.locations.where(parent_location_id: nil).with_a_box.to_a

    assert_equal 2, rooms.size
    assert rooms.all?(&:own_plane?)
    assert_nil rooms.first.storey
    assert_not rooms.first.overlaps?(rooms.last)
  end

  # THE MIRROR OF THE ONE ABOVE, and the reason there are two whole shapes: an
  # extent with no position inside nothing is the top of an interior.
  test "a file that gives a place a footprint and no parent loads" do
    world = document
    world["locations"].first.merge!("width" => 12, "depth" => 8)

    assert_predicate WorldSeed::Loader.new(world).load!.opening_location, :interior?
  end

  test "a file that places a room inside something with no footprint is refused" do
    world = laid_out
    world["locations"].last.delete("width")
    world["locations"].last.delete("depth")

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }

    assert_match(/no footprint of its own/, error.message)
  end

  test "a file whose parent names a location it does not declare is refused" do
    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(laid_out(parent: "The Drowned Chapel")).load! }

    assert_match(/does not declare as a location/, error.message)
  end

  test "a room that is its own parent is refused" do
    world = document
    world["locations"].first["parent"] = world["locations"].first["name"]

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }

    assert_match(/is its own `parent`/, error.message)
  end

  # A CONTAINMENT GRAPH WITH NO OUTERMOST PLACE: nothing that walks it upwards
  # has a stopping condition.
  test "two locations that contain each other are refused" do
    world = document
    world["locations"][0]["parent"] = world["locations"][1]["name"]
    world["locations"][1]["parent"] = world["locations"][0]["name"]

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }

    assert_match(/contain each other/, error.message)
  end

  test "a room zero paces across is refused" do
    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(laid_out(width: 0)).load! }

    assert_match(/at least one pace across/, error.message)
  end

  test "a box that is not whole numbers is refused" do
    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(laid_out(x: 1.5)).load! }

    assert_match(/whole numbers of paces/, error.message)
  end

  test "two rooms in the same place at once are refused, naming both" do
    world = laid_out
    world["locations"] << { "name" => "The Cellar Stair", "detail_level" => "stub", "teaser" => "Down.",
                            "parent" => "The Rusted Anchor", "x" => 5, "y" => 0, "z" => 0,
                            "width" => 4, "depth" => 4 }

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }

    assert_match(/The Office/, error.message)
    assert_match(/The Cellar Stair/, error.message)
    assert_match(/same place at once/, error.message)
  end

  test "two rooms sharing a wall load, because the intervals are half-open" do
    world = laid_out
    world["locations"] << { "name" => "The Cellar Stair", "detail_level" => "stub", "teaser" => "Down.",
                            "parent" => "The Rusted Anchor", "x" => 7, "y" => 0, "z" => 0,
                            "width" => 5, "depth" => 8 }

    assert_predicate WorldSeed::Loader.new(world).load!.locations.with_a_box.count, :positive?
  end

  # 2.5D: each floor is its own plane, so this is a building with two storeys
  # and not two rooms on top of each other.
  test "the same rectangle on a second storey loads" do
    world = laid_out
    world["locations"] << { "name" => "The Upstairs Room", "detail_level" => "stub", "teaser" => "Up.",
                            "parent" => "The Rusted Anchor", "x" => 0, "y" => 0, "z" => 1,
                            "width" => 7, "depth" => 8 }

    assert_equal 2, WorldSeed::Loader.new(world).load!.locations.with_a_box.count
  end

  # --- where in a room a file may put a thing or a person -------------------

  test "the fixture world's placed things load with their positions" do
    story = WorldSeed::Loader.new(interior_document).load!

    assert_equal Location::Spot.new(x: 5, y: 1),
                 Item.in_story(story).templates.by_name("brass tap key").sole.position
    assert_equal Location::Spot.new(x: 9, y: 3),
                 Item.in_story(story).templates.by_name("ledger box").sole.position
    assert_equal Location::Spot.new(x: 2, y: 6), story.protagonist.position
  end

  # A THING IN A PAIR OF HANDS IS IN NO ROOM, so it has no plane to be read in
  # -- which is what the file's tide table is there to prove.
  test "a thing the file puts in somebody's hands loads unplaced" do
    story = WorldSeed::Loader.new(interior_document).load!

    assert_nil Item.in_story(story).templates.by_name("tide table").sole.position
  end

  # BOTH DIRECTIONS, like the box keys and `danger` before them: deleting the
  # keys from a file and re-seeding has to take the thing out of that corner
  # again.
  test "deleting the position keys and re-seeding leaves the rows unplaced" do
    WorldSeed::Loader.new(interior_document).load!

    flattened = unplace(interior_document)
    story = WorldSeed::Loader.new(flattened).load!

    assert_empty Item.in_story(story).positioned
    assert_empty story.characters.positioned
  end

  # EVERY THING AND EVERY PERSON A FILE PLACES, TAKEN OUT OF ITS CORNER. It does
  # NOT touch a `locations` row's own `x` and `y`, which are two of a BOX's five
  # columns and a different question -- see `Location::Box` for the two frames.
  def unplace(world)
    world["characters"].each { |row| Location::Spot::COLUMNS.each { |column| row.delete(column) } }
    (world["characters"] + world["locations"]).each do |row|
      Array(row["items"]).each { |item| Location::Spot::COLUMNS.each { |column| item.delete(column) } }
    end
    world
  end

  # A file with a placed thing in it is held to every rule the records allow --
  # `#validate_boxes!`' argument said for a thing rather than a room.
  def with_a_placed_thing(**overrides)
    world = laid_out
    world["locations"].first["items"] = [ { "name" => "brass tap key",
                                            "description" => "A short brass key with a square bit." }
                                            .merge({ "x" => 3, "y" => 4 }.merge(overrides.transform_keys(&:to_s))) ]
    world
  end

  test "a file that places a thing inside its room loads" do
    story = WorldSeed::Loader.new(with_a_placed_thing).load!

    assert_equal Location::Spot.new(x: 3, y: 4),
                 Item.in_story(story).templates.by_name("brass tap key").sole.position
  end

  test "a file that carries half a position on a thing is refused, naming it" do
    error = assert_raises(WorldSeed::Loader::InvalidWorld) do
      WorldSeed::Loader.new(with_a_placed_thing(y: nil)).load!
    end

    assert_match(/brass tap key/, error.message)
    assert_match(/both numbers or neither/, error.message)
  end

  test "a position that is not whole numbers is refused" do
    error = assert_raises(WorldSeed::Loader::InvalidWorld) do
      WorldSeed::Loader.new(with_a_placed_thing(x: 1.5)).load!
    end

    assert_match(/whole numbers of paces/, error.message)
  end

  test "a file that places a thing outside its own room is refused" do
    error = assert_raises(WorldSeed::Loader::InvalidWorld) do
      WorldSeed::Loader.new(with_a_placed_thing(x: 40)).load!
    end

    assert_match(/outside the room it is in/, error.message)
  end

  # HALF-OPEN, like every interval in this programme: the room runs 0..6 along
  # x, so 7 is the far wall and is not a cell of its floor.
  test "a thing on the far wall of its room is refused and one cell short loads" do
    assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(with_a_placed_thing(x: 7)).load! }
    assert_nothing_raised { WorldSeed::Loader.new(with_a_placed_thing(x: 6)).load! }
  end

  # A PLANE THAT DOES NOT EXIST. The room the thing is in carries no box, so
  # there is nothing for the two numbers to be read against.
  test "a file that places a thing in a room with no box is refused" do
    world = document
    world["locations"].first["items"] = [ { "name" => "brass tap key",
                                            "description" => "A short brass key.", "x" => 1, "y" => 1 } ]

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }

    assert_match(/carries no box/, error.message)
  end

  test "a file that places a thing in somebody's hands is refused" do
    world = document
    world["characters"].first["items"] = [ { "name" => "brass tap key",
                                             "description" => "A short brass key.", "x" => 1, "y" => 1 } ]

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }

    assert_match(/something being carried is in no room/, error.message)
  end

  test "a file that places somebody outside the room it puts them in is refused" do
    world = laid_out
    world["characters"].first.merge!("location" => "The Office", "x" => 40, "y" => 1)

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }

    assert_match(/outside the room it is in/, error.message)
  end

  test "a file that places somebody who is in no room is refused" do
    world = laid_out
    world["characters"].first.merge!("x" => 1, "y" => 1)
    world["characters"].first.delete("location")

    error = assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(world).load! }

    assert_match(/is in no room/, error.message)
  end

  # The sweep's world of two floors and a keyed cellar stair, fresh on every
  # call, for `document`'s reason.
  def floors_world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/two-floors-and-a-key.yml").read)
  def guarded_world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-guarded-stair.yml").read)
  def deeper_world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-deeper-floor.yml").read)
  def stocked_world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-stocked-floor.yml").read)
  def town_world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-town-of-three-streets.yml").read)
  def planned_world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-planned-town.yml").read)
  def street_world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-town-of-one-street-in-stretches.yml").read)
  def named_world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-town-of-named-strips.yml").read)

  # Built fresh on every call so a test can edit it without touching another's.
  def document
    WorldSeed.parse(WorldSeed.dump(
      "format" => WorldSeed::FORMAT,
      "universe" => {
        "physics" => "Ordinary physics, ordinarily applied.",
        "technology" => "Steam, paper and pneumatic tubes.",
        "weapons" => "Batons, and the paperwork to justify one.",
        "geographies" => "A river delta, a levee, and the high ground behind it.",
        "civilizations" => "One city, one institution, and everybody else.",
        "history" => "A flood survey that never stopped surveying.",
        "economics" => "Wages in coin, standing in the record.",
        "politics" => "Whoever can make a document exist.",
        "religion" => "The world as a document being transcribed.",
        "races" => [
          { "name" => "Riverkin", "description" => "Delta-born, and unimpressed by paperwork." },
          { "name" => "Ashfolk", "description" => "Kept the records after the fire, and never gave them back." }
        ]
      },
      "story" => {
        "title" => "A Seeded World",
        "genre" => "bureaucratic mystery",
        "start_time" => "2026-08-31T18:40:00Z",
        "preface" => "An hour is missing out of the middle of your own daybook.",
        "summary" => "A clerk works out what happened in an hour nobody wrote down."
      },
      "opening_scene" => {
        "location" => "The Office",
        "characters" => [ "Vesper Aal" ],
        "description" => "You are still holding the stamp when the hallway goes quiet.",
        "summary" => "The clerk notices the gap in the daybook."
      },
      "characters" => [
        {
          "fullname" => "Vesper Aal", "race" => "Riverkin", "nickname" => "Vesp", "age" => 41,
          "sex" => "female", "is_protagonist" => true, "is_companion" => false,
          "backstory" => "Eleven years at the same desk, by request.",
          "personality" => "Precise, dry, unhurried.", "appearance" => "Upright, greying, ink to the knuckle.",
          "likes" => "A ledger that balances", "dislikes" => "Amendments in another hand",
          "fears" => "Signing something that closed a file",
          "items" => [ { "name" => "A Daybook", "description" => "Eleven years of her own handwriting.", "properties" => '{"registered": true}' } ]
        },
        {
          "fullname" => "Corbel Ashe", "race" => "Ashfolk", "location" => "The Closet", "nickname" => "Corbel",
          "age" => 33, "sex" => "male", "is_protagonist" => false, "is_companion" => false,
          "backstory" => "Kept the records after the fire.", "personality" => "Watchful and unhurried.",
          "appearance" => "Soot at the cuff, whatever he is wearing.",
          "likes" => "A shelf in the right order", "dislikes" => "Being asked twice",
          "fears" => "A door with no inventory number"
        }
      ],
      "locations" => [
        { "name" => "The Office", "detail_level" => "realized", "opening" => true,
          "teaser" => "Two desks and one missing hour.", "description" => "An office.", "lore" => "It has always been four clerks on paper." },
        { "name" => "The Closet", "detail_level" => "realized",
          "teaser" => "No inventory number.", "description" => "A closet, and no other door.", "lore" => "Shelved out in the wrong order.",
          "items" => [ { "name" => "A Private Index", "description" => "Two columns in a hand that is not hers.", "properties" => '{"registered": false}' } ] },
        { "name" => "The Hallway", "detail_level" => "stub", "teaser" => "Doors closing, one after another." }
      ],
      "connections" => [
        { "between" => [ "The Office", "The Closet" ], "distance" => "adjacent", "travel_method" => "walking" },
        { "between" => [ "The Office", "The Hallway" ], "distance" => "adjacent", "travel_method" => "walking" }
      ]
    ))
  end
end

# THE LOADER OVER A WORLD THE ENGINE HAS MOVED: the night is played on a
# scratch copy of the database (`PlaysOnRust`), where the engine, on a
# connection of its own, reads and writes the rows the loader then reconciles.
class WorldSeed::LoaderOverAMovedWorldTest < ActiveSupport::TestCase
  include PlaysOnRust

  # THE PHANTOM DOORWAY. The nightly shuffle repoints the far end of a mobile
  # room's doorway and preserves the count, so re-asserting the file's own
  # pair gives the room a second one -- which a later night then reports as
  # having moved when a player standing there sees no such thing. The night is
  # the engine's: a line played past midnight catches the world up.
  test "a doorway the world's own mechanic moved is not re-asserted as a second one" do
    story = WorldSeed::Loader.new(with_shuffle).load!
    mechanic = story.world_mechanics.sole
    at = mechanic.next_boundary_after(story.start_time)

    filed = doorways(story)
    game = Playthrough::Session.begin!(story).playthrough
    game.current_scene.update!(story_timestamp: at + 1.minute)
    Playthrough::RustEngine.play(game, "look")
    moved = doorways(story)

    assert_not_equal filed, moved, "the world did not move, so there is nothing to re-assert over"
    assert_equal at, mechanic.reload.last_run_at

    loader = WorldSeed::Loader.new(with_shuffle)
    assert_no_difference -> { LocationConnection.count } do
      loader.load!
    end

    assert_equal moved, doorways(story), "the file was re-asserted over the arrangement the world had moved to"
    assert_match(/left .* opening where the world put it/, loader.reconciled.join("\n"))
  end

  private

  # `WorldSeed::LoaderTest`'s world and its reading of the doorways.
  def with_shuffle = loader_test.send(:with_shuffle)
  def doorways(story) = loader_test.send(:doorways, story)
  def loader_test = @loader_test ||= WorldSeed::LoaderTest.new("helpers")
end
