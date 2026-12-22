require "test_helper"

class WorldSeed::ExporterTest < ActiveSupport::TestCase
  def setup
    @universe = create(:universe, race_names: [ "Elf", "Dwarf" ])
    @story = create(:story, universe: @universe, title: "A World To Export")
    @opening = create(:location, story: @story, name: "The Opening Room")
    @stub = create(:location, :stub, story: @story, name: "Somewhere Else")
    connect(@opening, @stub)
    connect(@stub, @opening)
    # The one Scene that is world rather than progress, and the one the loader
    # now requires. See the class comment on WorldSeed::Exporter.
    @arrival = create(:scene, :opening, story: @story, location: @opening,
                                        description: "The door is still swinging behind you.",
                                        summary: "The story opens.")
  end

  test "exports the whole graph" do
    document = WorldSeed::Exporter.new(@story).document

    assert_equal WorldSeed::FORMAT, document["format"]
    assert_equal @universe.physics, document.dig("universe", "physics")
    assert_equal %w[Dwarf Elf], document.dig("universe", "races").map { |race| race["name"] }
    assert_equal "A World To Export", document.dig("story", "title")
    assert_equal @story.genre, document.dig("story", "genre")
    assert_equal @story.preface, document.dig("story", "preface")
    assert_equal [ "The Opening Room", "Somewhere Else" ], document["locations"].map { |l| l["name"] }
    assert_equal %w[realized stub], document["locations"].map { |l| l["detail_level"] }
  end

  test "marks the opening location, which the loader has to create first" do
    document = WorldSeed::Exporter.new(@story).document

    assert_equal [ true ], document["locations"].filter_map { |location| location["opening"] }
    assert_equal @story.opening_location.name, document["locations"].first["name"]
  end

  test "writes an undirected edge once, and no time_to_travel" do
    document = WorldSeed::Exporter.new(@story).document

    assert_equal 1, document["connections"].size
    edge = document["connections"].first
    assert_equal [ "The Opening Room", "Somewhere Else" ], edge["between"]
    assert_equal "adjacent", edge["distance"]
    assert_equal "walking", edge["travel_method"]
    assert_not edge.key?("time_to_travel"), "time_to_travel is derived, not stored in the seed"
  end

  test "exports a character with its race by name and its items" do
    character = create(:character, story: @story, fullname: "Someone Specific", is_protagonist: true)
    create(:item, character: character, name: "A Sealed Letter")

    document = WorldSeed::Exporter.new(@story).document.fetch("characters").first

    assert_equal "Someone Specific", document["fullname"]
    assert_equal character.race.name, document["race"]
    assert_equal true, document["is_protagonist"]
    assert_equal [ "A Sealed Letter" ], document["items"].map { |item| item["name"] }
  end

  # A SEED FILE IS THE WORLD, NOT SOMEBODY'S PROGRESS. What a party is carrying
  # is `items.playthrough_id`, so it belongs in an export no more than a turn
  # log does -- and the protagonist's own items, which ARE exported, are the
  # story's starting inventory that every playthrough begins with a copy of.
  test "does not export what a party is carrying" do
    protagonist = create(:character, story: @story, fullname: "Someone Specific", is_protagonist: true)
    create(:item, character: protagonist, name: "A Sealed Letter")
    played = create(:playthrough, story: @story, character: protagonist, current_location: @opening)
    create(:item, :carried, playthrough: played, name: "Something They Picked Up")

    document = WorldSeed::Exporter.new(@story).document

    assert_equal [ "A Sealed Letter" ],
                 document.fetch("characters").first["items"].map { |item| item["name"] }
    assert_not_includes WorldSeed.dump(document), "Something They Picked Up"
  end

  # WHERE THE WORLD PUTS THEM. `Character.present_in` is the closed set `talk`
  # resolves against, so a world exported without it loads with nobody standing
  # anywhere -- and there is nobody in it to speak to.
  test "exports where a character stands, and says nothing when they stand nowhere" do
    create(:character, story: @story, fullname: "Someone Present", location: @opening)
    create(:character, story: @story, fullname: "Someone Removed")

    document = WorldSeed::Exporter.new(@story).document.fetch("characters")

    assert_equal "The Opening Room", document.first["location"]
    assert_not document.last.key?("location"), "nowhere is written by omission, like `opening` and `mobile`"
  end

  # A round trip is the real assertion: what comes out has to load back into the
  # same closed set it came from.
  test "a round trip keeps the cast standing where it stood" do
    create(:character, story: @story, fullname: "Someone Present", location: @opening, is_protagonist: true)
    document = WorldSeed::Exporter.new(@story).document
    document["story"]["title"] = "A World Reloaded"

    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load!
    opening = reloaded.locations.find_by(name: "The Opening Room")

    assert_equal [ "Someone Present" ], Character.present_in(opening).pluck(:fullname)
  end

  # NOWHERE ON PURPOSE, and the marker is written only when the record says so
  # -- the same "omitted rather than written false" rule `opening`, `mobile` and
  # `readable` follow.
  test "exports nowhere on purpose, and stays quiet about a plain nowhere" do
    create(:character, story: @story, fullname: "Someone Removed").absent!
    create(:character, story: @story, fullname: "Someone Unplaced")

    document = WorldSeed::Exporter.new(@story).document.fetch("characters")
    removed = document.detect { |row| row["fullname"] == "Someone Removed" }
    unplaced = document.detect { |row| row["fullname"] == "Someone Unplaced" }

    assert_equal true, removed["absent"]
    assert_not removed.key?("location")
    assert_not unplaced.key?("absent"), "an unmarked nowhere is the accidental one, and the file says nothing"
  end

  # The round trip is the real assertion: the marker has to come back as the
  # same state it went out as, or a re-seed would report a world working
  # exactly as written.
  test "a round trip keeps a character absent on purpose" do
    create(:character, story: @story, fullname: "Someone Present", location: @opening, is_protagonist: true)
    create(:character, story: @story, fullname: "Someone Removed").absent!
    document = WorldSeed::Exporter.new(@story).document
    document["story"]["title"] = "A World Reloaded"

    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load!

    assert_predicate reloaded.characters.find_by(fullname: "Someone Removed"), :absent?
  end

  # A row that says both things at once. Nothing in the app writes it --
  # `Character#move_to!` clears the marker when it places somebody -- so it
  # arrives through raw SQL, and the file is written as the records stand with
  # a warning saying which half has to go.
  test "warns about a character marked absent who is standing somewhere" do
    contradictory = create(:character, story: @story, fullname: "Someone Removed", location: @opening)
    contradictory.update_column(:deliberately_absent, true)

    exporter = WorldSeed::Exporter.new(@story)
    exporter.document

    assert_match(/Someone Removed is marked absent on purpose AND standing in The Opening Room/, exporter.warnings.join("\n"))
  end

  # An item is written under whichever of the two places it is in, and only
  # there: `Item` is in exactly one, so it is exported exactly once.
  test "exports an item lying in a location under that location" do
    create(:item, :lying, location: @opening, name: "A Ward Stamp")
    holder = create(:character, story: @story, fullname: "Someone Specific")
    create(:item, character: holder, name: "A Sealed Letter")

    document = WorldSeed::Exporter.new(@story).document

    assert_equal [ "A Ward Stamp" ], document["locations"].first["items"].map { |item| item["name"] }
    assert_not document["locations"].last.key?("items"), "a room with nothing in it says nothing"
    assert_equal [ "A Sealed Letter" ], document["characters"].first["items"].map { |item| item["name"] }
  end

  # `readable` IS OMITTED RATHER THAN WRITTEN FALSE, like `opening` and `mobile`:
  # the file says which things have writing on them and stays quiet about the
  # ones that do not.
  test "exports what is written on a readable thing and says nothing about the rest" do
    create(:item, :lying, :readable, location: @opening, name: "A Folded Note")
    create(:item, :lying, location: @opening, name: "A Ward Stamp")

    items = WorldSeed::Exporter.new(@story).document["locations"].first["items"].index_by { |item| item["name"] }

    assert_equal true, items["A Folded Note"]["readable"]
    assert_equal "Midnight. The Bell. They know about the maps.", items["A Folded Note"]["inscription"]
    assert_not items["A Ward Stamp"].key?("readable")
    assert_not items["A Ward Stamp"].key?("inscription")
  end

  # A readable thing nobody has read yet exports as readable with no words, which
  # is exactly what it is -- and reloads into the same shape.
  test "exports a readable thing whose words nobody has written down" do
    create(:item, :lying, :readable, :unwritten, location: @opening, name: "A Folded Note")

    item = WorldSeed::Exporter.new(@story).document["locations"].first["items"].sole

    assert_equal true, item["readable"]
    assert_not item.key?("inscription")
  end

  test "warns about a one-way edge instead of dropping it" do
    LocationConnection.find_by(location: @stub, connected_location: @opening).destroy!

    exporter = WorldSeed::Exporter.new(@story)
    exporter.document

    assert_equal 1, exporter.document["connections"].size
    assert_includes exporter.warnings.join("\n"), "only one direction exists"
  end

  test "warns about a value the fixed tables no longer accept" do
    LocationConnection.where(location: @opening).update_all(distance: "Just below the window")

    exporter = WorldSeed::Exporter.new(@story)
    exporter.document

    assert_includes exporter.warnings.join("\n"), "LocationConnection::DISTANCES"
  end

  # The opening arrival is world; every other scene is somebody's way through it.
  test "exports the opening arrival by natural key, and no timestamp" do
    cast = create(:character, story: @story, fullname: "Someone Present")
    @arrival.characters << cast

    document = WorldSeed::Exporter.new(@story).document.fetch("opening_scene")

    assert_equal "The Opening Room", document["location"]
    assert_equal [ "Someone Present" ], document["characters"]
    assert_equal "The door is still swinging behind you.", document["description"]
    assert_equal "The story opens.", document["summary"]
    assert_not document.key?("story_timestamp"), "an opening arrival happens at the story's start_time"
  end

  # A story built before opening arrivals existed exports without one, and the
  # loader refuses such a file -- so the exporter has to say so rather than
  # producing a file that fails three records into a seed.
  # --- a world's own mechanics ---------------------------------------------

  test "exports a world's mechanics, and never a last_run_at" do
    create(:world_mechanic, story: @story, name: "The nightly rearrangement",
                            description: "Nocturna floods the city at midnight.",
                            last_run_at: @story.start_time + 1.day)

    mechanics = WorldSeed::Exporter.new(@story).document["mechanics"]

    assert_equal 1, mechanics.size
    assert_equal "The nightly rearrangement", mechanics.first["name"]
    assert_equal "shuffle_connections", mechanics.first["kind"]
    assert_equal "nightly", mechanics.first["cadence"]
    assert_equal "Nocturna floods the city at midnight.", mechanics.first["description"]
    assert_not mechanics.first.key?("last_run_at"), "how far a mechanic has got is progress, not world"
  end

  test "a story with no mechanics has no mechanics key at all" do
    assert_not WorldSeed::Exporter.new(@story).document.key?("mechanics")
  end

  test "exports which locations move, and stays quiet about the ones that do not" do
    @stub.update!(mobile: true)

    locations = WorldSeed::Exporter.new(@story).document["locations"]

    assert_not locations.first.key?("mobile"), "a place that stays put should not say so"
    assert_equal true, locations.last["mobile"]
  end

  # --- a world that contains an enemy ---------------------------------------
  #
  # All three keys follow the "omitted rather than written out" rule `opening`,
  # `mobile`, `absent` and `readable` already follow: a file says which races
  # are monsters, who attacks the party and which rooms are dangerous, and stays
  # quiet about everything that is the ordinary case.

  test "exports which races are monsters, and stays quiet about the peoples" do
    create(:race, :monstrous, universe: @universe, name: "Nocturna-Blighted")

    races = WorldSeed::Exporter.new(@story).document.dig("universe", "races")
    blighted = races.find { |race| race["name"] == "Nocturna-Blighted" }

    assert_equal true, blighted["monstrous"]
    assert races.reject { |race| race["name"] == "Nocturna-Blighted" }.none? { |race| race.key?("monstrous") },
           "a people should not have to say it is not a monster"
  end

  test "exports who attacks the party, and stays quiet about everybody else" do
    create(:character, :protagonist, story: @story, fullname: "Isbet Marrow")
    create(:character, :monster, story: @story, fullname: "Marek Sollen")

    characters = WorldSeed::Exporter.new(@story).document["characters"]

    assert_not characters.first.key?("hostile"), "somebody who attacks nobody should not say so"
    assert_equal true, characters.last["hostile"]
  end

  test "exports how dangerous a room is, and stays quiet about a safe one" do
    @stub.update!(danger: "dangerous")

    locations = WorldSeed::Exporter.new(@story).document["locations"]

    assert_not locations.first.key?("danger"), "a safe room should not have to say so"
    assert_equal "dangerous", locations.last["danger"]
  end

  # WHAT BREAKS AND WHAT IT LANDS ON, quiet about a sturdy thing and a floor
  # that adds nothing, and back again whole.
  test "exports a thing's fragility and a room's surface, and a world with them round-trips" do
    create(:character, :protagonist, story: @story, fullname: "Isbet Marrow")
    create(:item, character: nil, location: @opening, name: "A Clay Jar", fragility: "brittle")
    create(:item, character: nil, location: @opening, name: "A Pewter Mug")
    @opening.update!(surface: "hard")

    document = WorldSeed::Exporter.new(@story).document
    opening = document["locations"].first
    assert_equal "hard", opening["surface"]
    assert_not document["locations"].last.key?("surface"), "a floor that adds nothing should not say so"
    items = opening["items"].index_by { |item| item["name"] }
    assert_equal "brittle", items["A Clay Jar"]["fragility"]
    assert_not items["A Pewter Mug"].key?("fragility"), "a sturdy thing should not have to say so"

    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load!
    assert_equal "hard", reloaded.locations.find_by(name: "The Opening Room").surface
    assert_equal "brittle", Item.in_story(reloaded).templates.find_by(name: "A Clay Jar").fragility
    assert_equal Item::STURDY, Item.in_story(reloaded).templates.find_by(name: "A Pewter Mug").fragility
  end

  # WHAT A THING IS MADE OF, quiet about a thing of no known material.
  test "exports the story's own limits, and a world with them round-trips" do
    create(:character, :protagonist, story: @story, fullname: "Isbet Marrow")
    assert_not WorldSeed::Exporter.new(@story).document["story"].key?("limits"), "a story with no limits of its own should not say so"

    @story.update!(people_limit: 20)
    assert_equal({ "people" => 20 }, WorldSeed::Exporter.new(@story).document.dig("story", "limits"))

    @story.update!(things_limit: 200)
    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(WorldSeed::Exporter.new(@story).document))).load!
    assert_equal [ 20, 200 ], [ reloaded.people_limit, reloaded.things_limit ]
  end

  # A FLOOR IS WRITTEN AS ITS PARAMETERS (`Floor`): the loader derives its
  # footprint and the engine lays out its rooms, so neither is written.
  test "exports a floor as its parameters, and a world with floors round-trips" do
    world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/two-floors-and-a-key.yml").read)
    story = WorldSeed::Loader.new(world).load!

    document = WorldSeed::Exporter.new(story).document
    rows = document["locations"].index_by { |row| row["name"] }
    assert_equal({ "rooms" => 4, "danger" => "uneasy", "hazard" => "none", "down" => "The Lower Floor" },
                 rows["The Upper Floor"]["floor"])
    assert_equal({ "rooms" => 2, "danger" => "dangerous", "hazard" => "unlit" }, rows["The Lower Floor"]["floor"])
    assert_not rows["The Upper Floor"].key?("width"), "the loader derives a floor's footprint"
    assert_not rows["The Old Cellar"].key?("floor")

    document["story"]["title"] = "Two Floors Again"
    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load!
    floors = ->(of) { Floor.where(location: of.locations).includes(:location, :down_location).order(:id).map { |floor| [ floor.location.name, floor.rooms, floor.danger, floor.hazard, floor.down_location&.name ] } }
    assert_equal floors.call(story), floors.call(reloaded)
    assert_equal [ 12, 12 ], reloaded.locations.find_by!(name: "The Upper Floor").slice(:width, :depth).values
  end

  # A TOWN IS WRITTEN AS ITS TWO PARAMETERS (`Town`), `square` only when it is
  # true, and a building of it keeps its building's word and its parent.
  test "exports a town as its parameters, and a world with a town round-trips" do
    world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-town-of-three-streets.yml").read)
    story = WorldSeed::Loader.new(world).load!

    document = WorldSeed::Exporter.new(story).document
    rows = document["locations"].index_by { |row| row["name"] }
    assert_equal({ "streets" => 3, "square" => true }, rows["Thornwick"]["town"])
    assert_not rows["Thornwick"].key?("width"), "a town nobody has laid out has no footprint"
    assert_equal [ "smithy", "Thornwick" ], rows["The Smithy"].values_at("kind", "parent")
    assert_not rows["The Inn"].key?("town")

    story.locations.find_by!(name: "Thornwick").town.update!(square: false)
    assert_equal({ "streets" => 3 }, WorldSeed::Exporter.new(story).document["locations"].find { |row| row["name"] == "Thornwick" }["town"])

    document["story"]["title"] = "A Town Again"
    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load!
    assert_equal [ 3, true ], reloaded.locations.find_by!(name: "Thornwick").town.slice(:streets, :square).values
  end

  # A LAID-OUT TOWN IS WRITTEN AS THE ROWS IT IS: its streets with their boxes,
  # its footprint and its doorways, so a fresh load is the same town already
  # laid out, and nothing lays it out again.
  test "a laid-out town round-trips laid out" do
    world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-town-of-three-streets.yml").read)
    story = WorldSeed::Loader.new(world).load!
    town = story.locations.find_by!(name: "Thornwick")
    town.update!(width: 40, depth: 20)
    square = create(:location, :stub, story: story, name: "Thornwick room 1", parent_location: town, kind: "square",
                                      x: 0, y: 0, z: 0, width: 20, depth: 20)
    street = create(:location, :stub, story: story, name: "Thornwick room 2", parent_location: town, kind: "street",
                                      x: 20, y: 0, z: 0, width: 20, depth: 20)
    lot = create(:location, :stub, story: story, name: "Thornwick house 1", parent_location: town, kind: "house",
                                   width: 6, depth: 6, teaser: "A house in Thornwick.")
    [ [ square, street ], [ street, lot ] ].each do |one, other|
      [ [ one, other ], [ other, one ] ].each { |from, to| create(:location_connection, location: from, connected_location: to, distance: "adjacent") }
    end

    document = WorldSeed::Exporter.new(story).document
    document["story"]["title"] = "A Town Laid Out Again"
    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load!
    again = reloaded.locations.find_by!(name: "Thornwick")

    assert_predicate again.town, :laid_out?
    assert_equal [ 40, 20 ], [ again.width, again.depth ]
    assert_equal [ "Thornwick room 1", "Thornwick room 2" ], again.town.streets_laid_out.map(&:name)
    assert_equal "house", reloaded.locations.find_by!(name: "Thornwick house 1").kind
    assert_equal reloaded.locations.find_by!(name: "Thornwick room 1"), Location::Interior.way_in(again)
  end

  # A PLANNED TOWN IS WRITTEN WITH ITS PLAN, the count beside it, so a fresh
  # load writes the same strips and plots back.
  test "a planned town round-trips with its plan" do
    world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-planned-town.yml").read)
    story = WorldSeed::Loader.new(world).load!

    document = WorldSeed::Exporter.new(story).document
    town = document["locations"].find { |row| row["name"] == "Ashby" }["town"]
    original = world["locations"].find { |row| row["name"] == "Ashby" }["town"]["plan"]
    assert_equal [ 3, true ], town.values_at("streets", "square")
    assert_equal original, town["plan"]

    document["story"]["title"] = "A Planned Town Again"
    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load!
    rows = ->(of) { of.locations.find_by!(name: "Ashby").town.plots.map { |plot| plot.attributes.except("id", "town_id", "building_id", "created_at", "updated_at").merge("building" => plot.building&.name) } }
    assert_equal rows.call(story), rows.call(reloaded)
  end

  test "a planned town's strip names round-trip, and a strip with none is written without one" do
    world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-town-of-named-strips.yml").read)
    world["locations"].find { |row| row["name"] == "Brindle" }["town"]["plan"]["strips"][1].delete("name")
    story = WorldSeed::Loader.new(world).load!

    strips = WorldSeed::Exporter.new(story).document["locations"].find { |row| row["name"] == "Brindle" }["town"]["plan"]["strips"]
    assert_equal [ "the market square", nil, "The Mill Yard" ], strips.map { |strip| strip["name"] }
    assert_not strips[1].key?("name")
    assert_equal world["locations"].find { |row| row["name"] == "Brindle" }["town"]["plan"]["strips"], strips
  end

  test "a planned town's strip streets round-trip, and a strip with none is written without one" do
    world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-town-of-one-street-in-stretches.yml").read)
    story = WorldSeed::Loader.new(world).load!

    strips = WorldSeed::Exporter.new(story).document["locations"].find { |row| row["name"] == "Wickham" }["town"]["plan"]["strips"]
    assert_equal [ nil, "Mill Lane", "Mill Lane" ], strips.map { |strip| strip["street"] }
    assert_not strips[0].key?("street")
    assert_equal world["locations"].find { |row| row["name"] == "Wickham" }["town"]["plan"]["strips"], strips
  end

  # WHO STANDS ON A FLOOR: its monster level, and its guards by full name, each
  # written as the file posted them -- `absent: true`, nowhere, with `stats` --
  # even once the layout has stood them in a room.
  test "exports a floor's monster level and guards, and a guarded world round-trips" do
    world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-guarded-stair.yml").read)
    world["locations"].find { |row| row["name"] == "The Upper Floor" }["floor"]["monster_level"] = 3
    story = WorldSeed::Loader.new(world).load!
    upper = story.locations.find_by!(name: "The Upper Floor")
    Location::Interior.lay_out!(upper)
    room = upper.child_locations.order(:id).second
    story.characters.find_by!(fullname: "Brask the Stairwarden").update!(location: room, deliberately_absent: false, x: room.x, y: room.y)

    document = WorldSeed::Exporter.new(story).document
    floor = document["locations"].find { |row| row["name"] == "The Upper Floor" }["floor"]
    assert_equal [ 3, [ "Brask the Stairwarden" ] ], floor.values_at("monster_level", "guards")
    assert_not document["locations"].find { |row| row["name"] == "The Lower Floor" }["floor"].key?("guards")
    brask = document["characters"].find { |row| row["fullname"] == "Brask the Stairwarden" }
    assert_equal true, brask["absent"]
    assert_not brask.key?("location")
    assert_not brask.key?("x")
    assert_equal({ "level" => 1, "hit_die" => 6, "strength" => 8, "dexterity" => 8, "will" => 8 }, brask["stats"])

    document["story"]["title"] = "A Guarded Stair Again"
    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load!
    again = reloaded.locations.find_by!(name: "The Upper Floor")
    assert_equal 3, again.floor.monster_level
    assert_equal [ "Brask the Stairwarden" ], again.posted_guards.pluck(:fullname)
    assert_predicate again.posted_guards.first, :deliberately_absent?
  end

  # WHETHER A FLOOR RAISES A LEVEL: written when it does, and left out when it
  # does not, since the loader reads it absent as false.
  test "exports a floor that raises a level, and it round-trips" do
    world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/three-floors-that-raise-you.yml").read)
    world["locations"].find { |row| row["name"] == "The Third Floor" }["floor"].delete("levels_up")
    story = WorldSeed::Loader.new(world).load!

    document = WorldSeed::Exporter.new(story).document
    floors = document["locations"].select { |row| row.key?("floor") }.to_h { |row| [ row["name"], row["floor"] ] }
    assert_equal true, floors.fetch("The First Floor")["levels_up"]
    assert_not floors.fetch("The Third Floor").key?("levels_up")

    document["story"]["title"] = "Three Floors Again"
    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load!
    assert_equal [ true, true, false ], reloaded.locations.joins(:floor).order(:id).map { |place| place.floor.levels_up }
  end

  # WHETHER A FLOOR FALLS: its minutes written when it has them, and left out
  # when it does not.
  test "exports a floor that falls, and it round-trips" do
    story = WorldSeed::Loader.new(WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-floor-that-falls.yml").read)).load!

    document = WorldSeed::Exporter.new(story).document
    floors = document["locations"].select { |row| row.key?("floor") }.to_h { |row| [ row["name"], row["floor"] ] }
    assert_equal 30, floors.fetch("The First Floor")["minutes"]
    assert_not floors.fetch("The Second Floor").key?("minutes")

    document["story"]["title"] = "A Floor That Falls Again"
    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load!
    assert_equal [ 30, nil ], reloaded.locations.joins(:floor).order(:id).map { |place| place.floor.minutes }
  end

  # WHAT A FLOOR IS STOCKED WITH, and a sanctuary on any place: written when
  # there is something to say, left out when there is not, and never the safe
  # room a floor's layout made, which is not written at all.
  test "exports a floor's supplies and a sanctuary, and they round-trip" do
    story = WorldSeed::Loader.new(WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-stocked-floor.yml").read)).load!
    story.locations.find_by!(name: "The Landing").update!(sanctuary: true)
    place = story.locations.find_by!(name: "The Stocked Floor")
    Location::Interior.lay_out!(place)
    place.child_locations.order(:id).last.update!(sanctuary: true)

    document = WorldSeed::Exporter.new(story).document
    rows = document["locations"].index_by { |row| row["name"] }
    assert_equal 1, rows.fetch("The Stocked Floor")["floor"]["safe_rooms"]
    assert_equal({ "count" => 2, "name" => "red draught",
                   "description" => "A stoppered glass vial of thick red liquid, warm to the touch. Drinking it closes wounds." },
                 rows.fetch("The Stocked Floor")["floor"]["healing"])
    assert rows.fetch("The Landing")["sanctuary"]
    assert_equal [ "The Landing" ], document["locations"].select { |row| row["sanctuary"] }.map { |row| row["name"] }

    document["story"]["title"] = "A Stocked Floor Again"
    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load!
    floor = reloaded.locations.find_by!(name: "The Stocked Floor").floor
    assert_equal [ 1, 2, "red draught" ], [ floor.safe_rooms, floor.healing_count, floor.healing_name ]
    assert_predicate reloaded.locations.find_by!(name: "The Landing"), :sanctuary?

    floor.update!(safe_rooms: 0, healing_count: 0, healing_name: nil, healing_description: nil)
    bare = WorldSeed::Exporter.new(reloaded).document["locations"].find { |row| row["name"] == "The Stocked Floor" }["floor"]
    assert_not bare.key?("safe_rooms")
    assert_not bare.key?("healing")
  end

  # AND A LAID-OUT FLOOR'S ROOMS ARE THE ENGINE'S, so they are not written: a
  # doorway onto one is written onto the floor, which is where the file had it,
  # and the loader lays a fresh copy out anew.
  test "a laid-out floor exports without its rooms, its doorways written onto the floor" do
    world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/two-floors-and-a-key.yml").read)
    story = WorldSeed::Loader.new(world).load!
    upper = story.locations.find_by!(name: "The Upper Floor")
    Location::Interior.lay_out!(upper)
    Location::Generator.new(upper).open_the_way_in!
    assert_empty upper.reload.exits, "the fixture moves the floor's doorways onto its rooms"

    exporter = WorldSeed::Exporter.new(story)
    document = exporter.document

    assert_equal world["locations"].map { |row| row["name"] }, document["locations"].map { |row| row["name"] }
    assert_equal world["connections"].map { |row| row["between"].sort }.sort,
                 document["connections"].map { |row| row["between"].sort }.sort
    stair = document["connections"].find { |row| row["between"].sort == [ "The Lower Floor", "The Upper Floor" ] }
    assert_equal [ "keyed", "stair key" ], stair.values_at("barrier", "key_template")
    assert(exporter.warnings.any? { |line| line.match?(/room\(s\) of a floor not exported/) })

    document["story"]["title"] = "Two Floors Again"
    WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load!
  end

  test "exports a thing's material, and a world with one round-trips" do
    create(:character, :protagonist, story: @story, fullname: "Isbet Marrow")
    create(:item, character: nil, location: @opening, name: "A Clay Jar", material: "pottery", fragility: "brittle")
    create(:item, character: nil, location: @opening, name: "A Pewter Mug")

    items = WorldSeed::Exporter.new(@story).document["locations"].first["items"].index_by { |item| item["name"] }
    assert_equal "pottery", items["A Clay Jar"]["material"]
    assert_not items["A Pewter Mug"].key?("material"), "a thing of no known material should not say so"

    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(WorldSeed::Exporter.new(@story).document))).load!
    assert_equal "pottery", Item.in_story(reloaded).templates.find_by(name: "A Clay Jar").material
    assert_nil Item.in_story(reloaded).templates.find_by(name: "A Pewter Mug").material
  end

  # WHAT STANDS IN A ROOM AND WHAT LIES ON IT, a kit's rows among them, and back
  # again whole: a generated world exported is a world file (`rake game:export`).
  test "exports fixtures, what lies on them and a kit's rows, and a world with them round-trips" do
    create(:character, :protagonist, story: @story, fullname: "Isbet Marrow")
    desk = create(:item, :fixture, location: @opening)
    create(:item, :lying, location: @opening, name: "ward stamp", within: desk, how: "on")
    create(:item, :lying, location: @opening, name: "coin", kit_key: "study/loose/coin")

    items = WorldSeed::Exporter.new(@story).document["locations"].first["items"].index_by { |item| item["name"] }
    assert_equal "closed", items["desk"]["holds"]
    assert_not items["desk"].key?("bulk"), "a fixture's bulk goes without saying"
    assert_equal "desk", items["ward stamp"]["within"]
    assert_equal "study/loose/coin", items["coin"]["kit_key"]
    assert_not items["coin"].key?("holds")

    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(WorldSeed::Exporter.new(@story).document))).load!
    templates = Item.in_story(reloaded).templates.index_by(&:name)
    assert_predicate templates["desk"], :fixture?
    assert_equal templates["desk"], templates["ward stamp"].within
    assert_equal "study/loose/coin", templates["coin"].kit_key
  end

  # AND HOW POPULATED IT IS, WHEN SOMEBODY PICKED A WORD. Quiet about a room
  # nobody picked for, which is not `danger`'s omission one test up: there the
  # absent key means the column's default, here it means *nobody picked*, and
  # that is exactly what nil is (`Location::Population`).
  test "exports how populated a room is, and stays quiet about a room nobody picked for" do
    # The factory gives a room a word, because a nil one would make it roll a die
    # (see `test/factories/locations.rb`); this test is about the room that has
    # none, so it says so.
    @opening.update!(population: nil)
    @stub.update!(population: "a crowd")

    locations = WorldSeed::Exporter.new(@story).document["locations"]

    assert_not locations.first.key?("population"), "a room nobody picked for should not claim a word"
    assert_equal "a crowd", locations.last["population"]
  end

  test "exports what sort of place a room is and how cluttered, and round-trips both" do
    @stub.update!(kind: "shore", density: "sparse")

    document = WorldSeed::Exporter.new(@story).document
    assert_not document["locations"].first.key?("kind"), "a room nobody picked for should not claim a word"
    assert_not document["locations"].first.key?("density")
    assert_equal [ "shore", "sparse" ], document["locations"].last.values_at("kind", "density")

    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load!
    assert_equal [ "shore", "sparse" ], reloaded.locations.find_by(name: @stub.name).then { |room| [ room.kind, room.density ] }
  end

  test "a room the narrator called empty round-trips as empty rather than as unpicked" do
    @opening.update!(population: nil)
    @stub.update!(population: "nobody")

    document = WorldSeed::Exporter.new(@story).document
    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load!

    assert_equal "nobody", reloaded.locations.find_by(name: @stub.name).population
    assert_nil reloaded.locations.find_by(name: "The Opening Room").population
  end

  # A round trip is the only thing that proves the two halves agree, and it is
  # what `SeededWorldsTest` asserts over the checked-in files.
  test "a world with a monster in it round-trips" do
    race = create(:race, :monstrous, universe: @universe, name: "Nocturna-Blighted")
    create(:character, :protagonist, story: @story, fullname: "Isbet Marrow")
    create(:character, story: @story, race: race, hostile: true, location: @opening,
                       fullname: "Marek Sollen", hit_die: 10)
    @opening.update!(danger: "deadly")

    document = WorldSeed::Exporter.new(@story).document
    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load!

    assert_predicate reloaded.universe.races.find_by(name: "Nocturna-Blighted"), :monstrous?
    assert_predicate reloaded.characters.find_by(fullname: "Marek Sollen"), :hostile?
    assert_equal "deadly", reloaded.locations.find_by(name: "The Opening Room").danger
  end

  test "warns about the world events it does not export" do
    mechanic = create(:world_mechanic, story: @story)
    create(:world_event, world_mechanic: mechanic, story: @story)

    exporter = WorldSeed::Exporter.new(@story)
    exporter.document

    assert exporter.warnings.any? { |warning| warning.include?("world event") }
  end

  test "warns loudly when a story has no opening arrival to export" do
    @arrival.destroy!

    exporter = WorldSeed::Exporter.new(@story)

    assert_nil exporter.document["opening_scene"]
    assert_includes exporter.warnings.join("\n"), "WILL NOT LOAD"
  end

  test "warns about the progress it does not export" do
    create(:scene, story: @story, location: @opening)
    create(:playthrough, story: @story)

    exporter = WorldSeed::Exporter.new(@story)
    exporter.document

    assert_includes exporter.warnings.join("\n"), "scene(s) not exported"
    assert_includes exporter.warnings.join("\n"), "playthrough(s) not exported"
  end

  # CONVERSATION HISTORY IS PROGRESS, and it is left out deliberately rather
  # than by omission -- so it is said out loud like everything else that is. A
  # `Chat` is what one player said to one character on one playthrough; seeding
  # it would hand a character memories of somebody who does not exist.
  test "warns about the conversation history it does not export" do
    playthrough = create(:playthrough, story: @story)
    create(:chat, playthrough: playthrough, purpose: Chat::CHARACTER)

    exporter = WorldSeed::Exporter.new(@story)
    document = exporter.document

    assert_includes exporter.warnings.join("\n"), "conversation(s) not exported"
    assert_equal [], document.keys & %w[chats messages conversations]
  end

  test "writes a commented, parseable file" do
    Dir.mktmpdir do |directory|
      path = WorldSeed::Exporter.new(@story).write!(path: File.join(directory, "exported.yml"))
      contents = path.read

      assert contents.start_with?("# A World To Export"), "the file opens with a comment naming the world"
      assert_match(/hand/i, contents)
      assert_equal "A World To Export", WorldSeed.parse(contents).dig("story", "title")
    end
  end

  test "keeps a hand-written comment header when re-exporting over a file" do
    Dir.mktmpdir do |directory|
      path = File.join(directory, "exported.yml")
      File.write(path, "# A note somebody wrote by hand.\n#\n# Second line.\n")

      contents = WorldSeed::Exporter.new(@story).write!(path: path).read

      assert contents.start_with?("# A note somebody wrote by hand.\n#\n# Second line.\n")
      assert_equal "A World To Export", WorldSeed.parse(contents).dig("story", "title")
    end
  end

  test "names its own file after the story title" do
    assert_equal "a-world-to-export", WorldSeed.slug(@story.title)
    assert_equal "the-lunar-cartographer", WorldSeed.slug("The Lunar Cartographer")
  end

  test "keeps prose in a block scalar so an edit is a one-line diff" do
    yaml = WorldSeed.dump(WorldSeed::Exporter.new(@story).document)

    assert_includes yaml, "  physics: |-\n"
    assert_equal @universe.physics, WorldSeed.parse(yaml).dig("universe", "physics")
  end

  # The point of the exporter is that a world survives a schema change: export,
  # reload, export, and the file has to be the same file. If it is not, the
  # checked-in worlds drift from what the tooling produces.
  test "a world round-trips through export, load and export unchanged" do
    first = WorldSeed.dump(WorldSeed::Exporter.new(@story).document)

    @story.destroy!
    @universe.destroy!
    reloaded = WorldSeed::Loader.new(WorldSeed.parse(first)).load!

    assert_equal first, WorldSeed.dump(WorldSeed::Exporter.new(reloaded).document)
  end

  # The same guarantee for the keys a moving world adds: `mobile` and
  # `mechanics` have to survive the same export -> load -> export loop, or the
  # checked-in world stops moving the next time somebody re-exports it.
  test "a moving world round-trips with its mechanics and its mobile places" do
    third = create(:location, :stub, story: @story, name: "The Fixed Tower")
    fourth = create(:location, :stub, story: @story, name: "The Fixed Circle")
    connect(@stub, third)
    connect(third, @stub)
    connect(@opening, fourth)
    connect(fourth, @opening)
    @opening.update!(mobile: true)
    @stub.update!(mobile: true)
    create(:world_mechanic, story: @story, name: "The nightly rearrangement")

    first = WorldSeed.dump(WorldSeed::Exporter.new(@story).document)

    @story.destroy!
    @universe.destroy!
    reloaded = WorldSeed::Loader.new(WorldSeed.parse(first)).load!

    assert_equal first, WorldSeed.dump(WorldSeed::Exporter.new(reloaded).document)
    assert_equal 2, reloaded.locations.mobile.count
    assert_equal "shuffle_connections", reloaded.world_mechanics.sole.kind
  end

  # --- the sheet: the stat block and the three abilities ---------------------

  test "exports a character's whole sheet, so re-seeding gives back the same body" do
    create(:character, :protagonist, story: @story, level: 2, hit_die: 10,
           strength: 7, dexterity: 15, will: 18)

    stats = WorldSeed::Exporter.new(@story).document["characters"].first["stats"]

    assert_equal({ "level" => 2, "hit_die" => 10, "strength" => 7, "dexterity" => 15, "will" => 18 }, stats)
  end

  # The keys come out in `WorldSeed::Loader::STAT_KEYS` order so the file reads
  # the way the sheet does: what the body is, then what it can do.
  test "the sheet's keys are written in the order the loader states" do
    create(:character, :protagonist, story: @story)

    stats = WorldSeed::Exporter.new(@story).document["characters"].first["stats"]

    assert_equal WorldSeed::Loader::STAT_KEYS, stats.keys
  end

  # Omitted rather than written null, like `opening`, `mobile`, `absent` and
  # `readable`: the file says which bodies the world decided and stays quiet
  # about the ones nobody has.
  test "a character with no sheet at all carries no stats key" do
    create(:character, :protagonist, :without_a_sheet, story: @story)

    assert_not WorldSeed::Exporter.new(@story).document["characters"].first.key?("stats")
  end

  # HALF A SHEET CANNOT GO IN A FILE, because the loader takes all five keys or
  # none -- so the honest export omits `stats` and says so, rather than writing
  # a mapping that would refuse to load or dropping a hand-authored hit die in
  # silence. It is exactly what a database looks like between the migration and
  # `rake game:backfill_stat_blocks`.
  test "a body with no abilities exports no stats key and is named in the warnings" do
    create(:character, :protagonist, :without_abilities, story: @story, level: 2, hit_die: 10)

    exporter = WorldSeed::Exporter.new(@story)

    assert_not exporter.document["characters"].first.key?("stats")
    assert_match(/a stat block and no abilities/, exporter.warnings.join("\n"))
  end

  # Export, load the file back over the world it came from, export again: the
  # file has to be the same file, which is the whole point of the exporter and
  # the one way a re-seed can be trusted not to drift a body.
  test "a whole sheet survives a round trip" do
    character = create(:character, :protagonist, story: @story, level: 3, hit_die: 6,
                       strength: 4, dexterity: 11, will: 17)
    first = WorldSeed.dump(WorldSeed::Exporter.new(@story).document)

    character.update!(level: 1, hit_die: 8, strength: 12, dexterity: 12, will: 12)
    reloaded = WorldSeed::Loader.new(WorldSeed.parse(first)).load!

    assert_equal [ 3, 6, 4, 11, 17 ],
                 [ reloaded.protagonist.level, reloaded.protagonist.hit_die,
                   reloaded.protagonist.strength, reloaded.protagonist.dexterity, reloaded.protagonist.will ]
    assert_equal first, WorldSeed.dump(WorldSeed::Exporter.new(reloaded).document)
  end

  # WHAT THE PLAYER CALLS SOMEBODY. Omitted rather than written as an empty
  # list, like every optional key here, so a world nobody wrote a `called:`
  # into reads back as its own file.
  test "exports what the player calls a person, and says nothing for a person nobody calls anything" do
    create(:character, :protagonist, story: @story, fullname: "Ida Marsh")
    create(:character, story: @story, fullname: "Annis Marsh", called: %w[mother ma])

    document = WorldSeed::Exporter.new(@story).document.fetch("characters").index_by { |row| row["fullname"] }

    assert_equal %w[mother ma], document.dig("Annis Marsh", "called")
    assert_not document.fetch("Ida Marsh").key?("called")
  end

  # Export, load the file back over the world it came from, export again: the
  # names come back on the same person, and the file is the same file.
  test "what the player calls a person survives a round trip" do
    create(:character, :protagonist, story: @story, fullname: "Ida Marsh")
    annis = create(:character, story: @story, fullname: "Annis Marsh", called: %w[mother ma])
    first = WorldSeed.dump(WorldSeed::Exporter.new(@story).document)

    annis.update!(called: [])
    reloaded = WorldSeed::Loader.new(WorldSeed.parse(first)).load!

    assert_equal %w[mother ma], reloaded.characters.find_by(fullname: "Annis Marsh").called
    assert_equal first, WorldSeed.dump(WorldSeed::Exporter.new(reloaded).document)
  end

  private

  # ------------------------------------------------------------------------
  # WHAT A PLACE DOES TO SOMEBODY STANDING IN IT, AND WHAT WALKING A DOORWAY
  # COSTS. Both are world data, so both belong in a seed file -- and the round
  # trip is the real assertion, because a file that exports a hazard and loads
  # back without one is worse than one that never had it.

  test "exports a room's hazard, and stays quiet about the rooms with none" do
    @stub.update!(hazard: "unlit", hazard_die: 6)

    document = WorldSeed::Exporter.new(@story).document

    hazardous = document["locations"].find { |row| row["name"] == "Somewhere Else" }
    assert_equal "unlit", hazardous["hazard"]
    assert_equal 6, hazardous["hazard_die"]
    assert_not document["locations"].find { |row| row["name"] == "The Opening Room" }.key?("hazard")
  end

  # THE ROUND TRIP: `hazard_from` names the room you are leaving, so the one
  # directed row that carried the hazard has to be the one that carries it
  # again -- and the other one still has none.
  test "a round trip keeps a doorway's hazard on the same one direction" do
    LocationConnection.walked(@opening, @stub).update!(hazard: "drop", hazard_die: 4)

    document = WorldSeed::Exporter.new(@story).document
    edge = document["connections"].first
    assert_equal "drop", edge["hazard"]
    assert_equal 4, edge["hazard_die"]
    assert_equal "The Opening Room", edge["hazard_from"]

    @story.update!(title: "A World Re-Seeded")
    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load!
    opening = reloaded.locations.find_by(name: "The Opening Room")
    elsewhere = reloaded.locations.find_by(name: "Somewhere Else")

    assert_equal "drop", LocationConnection.walked(opening, elsewhere).hazard
    assert_nil LocationConnection.walked(elsewhere, opening).hazard
  end

  test "an ordinary doorway exports no hazard keys at all" do
    edge = WorldSeed::Exporter.new(@story).document["connections"].first

    assert_equal %w[between distance travel_method], edge.keys
  end

  # BOTH DIRECTIONS HAZARDOUS IS NOT EXPORTABLE -- a file has one
  # `hazard_from` -- so it is warned about rather than halved, which is the rule
  # a disagreeing pair is already under.
  test "warns when both directions carry a hazard" do
    LocationConnection.walked(@opening, @stub).update!(hazard: "drop", hazard_die: 4)
    LocationConnection.walked(@stub, @opening).update!(hazard: "undertow", hazard_die: 4)

    exporter = WorldSeed::Exporter.new(@story)
    exporter.document

    assert exporter.warnings.any? { |line| line.include?("both directions carry a hazard") }
  end

  def connect(from, to)
    create(:location_connection, :short_distance, location: from, connected_location: to)
  end
  # --- an interior, since the rulings of 2026-09-06 --------------------------
  #
  # A ROUND TRIP IS THE ONLY THING THAT PROVES THE TWO HALVES AGREE, which is
  # what every other geometry-free key in this file is held to as well.

  test "a place with a footprint exports its extent and no position" do
    @opening.update!(width: 12, depth: 8)
    document = WorldSeed::Exporter.new(@story).document
    place = document["locations"].detect { |row| row["name"] == "The Opening Room" }

    assert_equal 12, place["width"]
    assert_equal 8, place["depth"]
    Location::Box::POSITION.each { |column| assert_not place.key?(column), "exported a #{column} it does not have" }
  end

  # OMITTED RATHER THAN WRITTEN NULL, which is the rule every key in this format
  # follows -- and it is what keeps the three checked-in worlds byte-identical
  # through an export, since they are left flat on purpose.
  test "a flat world exports no geometry keys at all" do
    document = WorldSeed::Exporter.new(@story).document

    document["locations"].each do |row|
      (Location::Box::COLUMNS + [ "parent" ]).each do |key|
        assert_not row.key?(key), "#{row["name"]} exported a #{key} it does not have"
      end
    end
  end

  test "a two-room interior round-trips through export, load and export unchanged" do
    place = create(:location, :stub, story: @story, name: "The Rusted Anchor", width: 12, depth: 8)
    create(:location, story: @story, parent_location: place, name: "The Taproom",
                      x: 0, y: 0, z: 0, width: 7, depth: 8)
    create(:location, story: @story, parent_location: place, name: "The Back Room",
                      x: 7, y: 0, z: 0, width: 5, depth: 8)

    once = WorldSeed::Exporter.new(@story).document
    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(once))).load!
    twice = WorldSeed::Exporter.new(reloaded).document

    assert_equal once, twice
  end

  # THE PARENT GOES OUT AS A NAME, like every other cross reference in the
  # format: ids do not survive a re-seed.
  test "containment exports as the parent's name, and loads back onto the same rows" do
    place = create(:location, :stub, story: @story, name: "The Rusted Anchor", width: 12, depth: 8)
    create(:location, story: @story, parent_location: place, name: "The Taproom",
                      x: 0, y: 0, z: 0, width: 7, depth: 8)

    document = WorldSeed::Exporter.new(@story).document
    taproom = document["locations"].detect { |row| row["name"] == "The Taproom" }

    assert_equal "The Rusted Anchor", taproom["parent"]

    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load!
    assert_equal "The Rusted Anchor", reloaded.locations.find_by(name: "The Taproom").parent_location.name
  end

  # A ROW THAT GOT PAST THE APP. `Location#a_box_is_whole` refuses to save this,
  # so the file is written as the records stand and the warning is where the
  # person editing it finds out -- rather than the exporter quietly inventing
  # the two numbers that are missing.
  test "a place carrying part of a box is exported as it stands, with a warning" do
    @stub.update_columns(x: 3, y: 4)
    exporter = WorldSeed::Exporter.new(@story)
    document = exporter.document

    assert_equal 3, document["locations"].detect { |row| row["name"] == "Somewhere Else" }["x"]
    assert_match(/neither a footprint nor a box/, exporter.warnings.join)
  end

  # THE OTHER THREE SHAPES THE LOADER REFUSES. Each of these exported silently
  # before, so `rake game:export` produced a file `rake game:seed` rejected with
  # nothing said -- and the round trip below is what proves the warning is about
  # a real refusal rather than a guess at one.

  # WHAT DESTROYING A PLACE LEAVES BEHIND: `dependent: :nullify` on
  # `child_locations` keeps the rooms and takes their parent away, so a story
  # can genuinely be in this state without anybody touching SQL.
  test "a room left placed inside nothing is exported as it stands, with a warning" do
    place = create(:location, :stub, story: @story, name: "The Rusted Anchor", width: 12, depth: 8)
    create(:location, story: @story, parent_location: place, name: "The Taproom",
                      x: 3, y: 0, z: 0, width: 7, depth: 8)
    place.destroy!

    exporter = WorldSeed::Exporter.new(@story.reload)
    document = exporter.document

    assert_equal 3, document["locations"].detect { |row| row["name"] == "The Taproom" }["x"]
    assert_match(/location_with_a_box_and_no_parent/, exporter.warnings.join)
    assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load! }
  end

  test "a room boxed at its own origin inside nothing exports with no warning, and loads" do
    create(:location, story: @story, name: "The Pit-Head", x: 0, y: 0, z: 0, width: 7, depth: 8)

    exporter = WorldSeed::Exporter.new(@story)
    document = exporter.document

    assert_equal 7, document["locations"].detect { |row| row["name"] == "The Pit-Head" }["width"]
    assert_no_match(/will not load/, exporter.warnings.join)
    assert_no_match(/location_with_a_box_and_no_parent/, exporter.warnings.join)
    assert_nothing_raised { WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load! }
  end

  test "a room placed inside a place with no footprint is exported as it stands, with a warning" do
    place = create(:location, :stub, story: @story, name: "The Rusted Anchor")
    create(:location, story: @story, parent_location: place, name: "The Taproom",
                      x: 0, y: 0, z: 0, width: 7, depth: 8)

    exporter = WorldSeed::Exporter.new(@story)
    document = exporter.document

    assert_match(/location_with_a_box_outside_a_footprint/, exporter.warnings.join)
    assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load! }
  end

  test "two rooms in the same place at once are exported as they stand, with a warning" do
    place = create(:location, :stub, story: @story, name: "The Rusted Anchor", width: 12, depth: 8)
    create(:location, story: @story, parent_location: place, name: "The Taproom",
                      x: 0, y: 0, z: 0, width: 7, depth: 8)
    create(:location, story: @story, parent_location: place, name: "The Back Room",
                      x: 6, y: 0, z: 0, width: 5, depth: 8)

    exporter = WorldSeed::Exporter.new(@story)
    document = exporter.document

    assert_match(/overlapping_sibling_locations/, exporter.warnings.join)
    assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load! }
  end

  # `Location::Box.shape` calls this a whole footprint, so nothing else in the
  # export notices it -- and the loader refuses the file anyway.
  test "a place zero paces across is exported as it stands, with a warning" do
    @stub.update_columns(width: 0, depth: 8)

    exporter = WorldSeed::Exporter.new(@story)
    document = exporter.document

    assert_equal 0, document["locations"].detect { |row| row["name"] == "Somewhere Else" }["width"]
    assert_match(/location_with_an_impossible_extent/, exporter.warnings.join)
    assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load! }
  end

  # A WORLD WITH NO OUTERMOST PLACE. The export writes both `parent` keys as
  # they stand, so the ring survives into the file and the loader refuses it.
  test "two places inside each other are exported as they stand, with a warning" do
    place = create(:location, :stub, story: @story, name: "The Rusted Anchor")
    room = create(:location, story: @story, parent_location: place, name: "The Taproom")
    place.update_column(:parent_location_id, room.id)

    exporter = WorldSeed::Exporter.new(@story)
    document = exporter.document

    assert_equal "The Taproom", document["locations"].detect { |row| row["name"] == "The Rusted Anchor" }["parent"]
    assert_equal 1, exporter.warnings.grep(/locations_containing_each_other/).size
    assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load! }
  end

  test "a place that is its own parent is exported as it stands, with a warning" do
    @stub.update_column(:parent_location_id, @stub.id)

    exporter = WorldSeed::Exporter.new(@story)
    document = exporter.document

    assert_match(/locations_containing_each_other/, exporter.warnings.join)
    assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load! }
  end

  # THE ONE THAT MUST STAY QUIET: a well formed interior, and the shape every
  # generated world gets from slice 2 on.
  test "a well formed interior exports with no geometry warning at all" do
    place = create(:location, :stub, story: @story, name: "The Rusted Anchor", width: 12, depth: 8)
    create(:location, story: @story, parent_location: place, name: "The Taproom",
                      x: 0, y: 0, z: 0, width: 7, depth: 8)
    create(:location, story: @story, parent_location: place, name: "The Back Room",
                      x: 7, y: 0, z: 0, width: 5, depth: 8)

    exporter = WorldSeed::Exporter.new(@story)
    exporter.document

    assert_empty exporter.warnings.grep(/location_with_|overlapping_sibling_locations|locations_containing_each_other|pace across/)
  end

  # --- where in a room a thing or a person is, since slice 4 ----------------

  # A PLACE WITH ONE ROOM IN IT, which is the only shape a position can be read
  # in: coordinates are local to a parent (`Location::Box`).
  def a_room_inside_a_place
    place = create(:location, :stub, story: @story, name: "The Rusted Anchor", width: 12, depth: 8)
    create(:location, story: @story, parent_location: place, name: "The Taproom",
                      x: 0, y: 0, z: 0, width: 7, depth: 8)
  end

  test "a placed thing and a placed person export their positions" do
    taproom = a_room_inside_a_place
    create(:item, character: nil, location: taproom, name: "brass tap key", x: 5, y: 1)
    create(:character, story: @story, location: taproom, fullname: "Nell Cawsand", x: 2, y: 6)

    document = WorldSeed::Exporter.new(@story).document
    key = document["locations"].detect { |row| row["name"] == "The Taproom" }["items"].sole
    nell = document["characters"].detect { |row| row["fullname"] == "Nell Cawsand" }

    assert_equal [ 5, 1 ], [ key["x"], key["y"] ]
    assert_equal [ 2, 6 ], [ nell["x"], nell["y"] ]
  end

  # OMITTED RATHER THAN WRITTEN NULL, which is the rule every key in this format
  # follows -- and what keeps the three checked-in worlds byte-identical through
  # an export, since they are flat on purpose and nothing in them is placed.
  test "a world that places nothing exports no position keys at all" do
    create(:item, character: nil, location: @opening, name: "brass tap key")
    create(:character, story: @story, location: @opening, fullname: "Nell Cawsand")

    document = WorldSeed::Exporter.new(@story).document
    rows = document["characters"] + document["locations"] +
           (document["characters"] + document["locations"]).flat_map { |row| Array(row["items"]) }

    rows.each do |row|
      next if row.key?("width")

      Location::Spot::COLUMNS.each { |key| assert_not row.key?(key), "#{row.values.first} exported a #{key}" }
    end
  end

  # A THING IN A PAIR OF HANDS HAS NO POSITION TO EXPORT, because it is in no
  # room -- so `#items_document` writes nothing there without knowing which
  # owner it was called for.
  test "a thing exported under a character carries no position" do
    create(:character, story: @story, fullname: "Nell Cawsand").tap do |nell|
      create(:item, character: nell, location: nil, name: "tide table")
    end

    nell = WorldSeed::Exporter.new(@story).document["characters"].detect { |row| row["fullname"] == "Nell Cawsand" }

    Location::Spot::COLUMNS.each { |key| assert_not nell["items"].sole.key?(key) }
  end

  test "placed things round-trip through export, load and export unchanged" do
    taproom = a_room_inside_a_place
    create(:item, character: nil, location: taproom, name: "brass tap key", x: 5, y: 1)
    create(:character, story: @story, location: taproom, fullname: "Nell Cawsand", x: 2, y: 6)

    once = WorldSeed::Exporter.new(@story).document
    reloaded = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(once))).load!
    twice = WorldSeed::Exporter.new(reloaded).document

    assert_equal once, twice
  end

  # NO PLAYTHROUGH'S OWN COPY IS EXPORTED, so no warning may name one: a
  # warning about a row that is not in the file would send its reader looking
  # for something they cannot edit.
  test "one game's own copy out of bounds is neither exported nor warned about" do
    taproom = a_room_inside_a_place
    template = create(:item, character: nil, location: taproom, name: "brass tap key", x: 5, y: 1)
    copy = create(:item, character: nil, location: taproom, playthrough: create(:playthrough, story: @story),
                         template: template)
    copy.update_columns(x: 99, y: 99)

    exporter = WorldSeed::Exporter.new(@story)
    document = exporter.document

    assert_equal 1, document["locations"].detect { |row| row["name"] == "The Taproom" }["items"].size
    assert_empty exporter.warnings.grep(/thing_outside_the_room_it_is_in/)
  end

  # NOTHING IS TIDIED ON THE WAY OUT, which is the partial box's rule said for a
  # position: the file is written as the records stand, the loader refuses it,
  # and this warning is where the person editing it finds out why.
  test "a thing outside its room is exported as it stands, with a warning" do
    taproom = a_room_inside_a_place
    create(:item, character: nil, location: taproom, name: "brass tap key").update_columns(x: 40, y: 40)

    exporter = WorldSeed::Exporter.new(@story)
    document = exporter.document

    assert_match(/outside the room it is in/, exporter.warnings.join)
    assert_no_match(/both numbers or neither/, exporter.warnings.join)
    assert_equal 40, document["locations"].detect { |row| row["name"] == "The Taproom" }["items"].sole["x"]
    assert_raises(WorldSeed::Loader::InvalidWorld) { WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load! }
  end

  # AND IT SAYS WHICH OF THE THREE FAULTS IT IS. Half a position is not a
  # position, so there is nothing for it to be outside of -- a warning that
  # called this row a thing through a wall would send whoever reads it to the
  # room's dimensions to fix a column that is simply empty. The trailing
  # sentence of every one of these warnings lists all three finding codes, so
  # asserting a code proves nothing about which fault was named; the phrase
  # does.
  test "half a position is exported as it stands, named as half a position" do
    taproom = a_room_inside_a_place
    create(:item, character: nil, location: taproom, name: "brass tap key").update_column(:x, 3)

    exporter = WorldSeed::Exporter.new(@story)
    exporter.document

    assert_match(/part-placed/, exporter.warnings.join)
    assert_match(/carries x and not the other of x, y/, exporter.warnings.join)
    assert_match(/a position is both numbers or neither/, exporter.warnings.join)
    assert_no_match(/outside the room it is in:/, exporter.warnings.join)
    assert_no_match(/no plane to read/, exporter.warnings.join)
  end

  test "a position in a room with no box is exported as it stands, with a warning" do
    create(:item, character: nil, location: @opening, name: "brass tap key").update_columns(x: 1, y: 1)

    exporter = WorldSeed::Exporter.new(@story)
    exporter.document

    assert_match(/The Opening Room has no box/, exporter.warnings.join)
    assert_no_match(/both numbers or neither/, exporter.warnings.join)
    assert_no_match(/outside the room it is in:/, exporter.warnings.join)
  end

  # THE ONE THAT MUST STAY QUIET: things placed properly inside their rooms,
  # which is the shape every laid-out world gets from this slice on.
  test "well placed things export with no position warning at all" do
    taproom = a_room_inside_a_place
    create(:item, character: nil, location: taproom, name: "brass tap key", x: 5, y: 1)
    create(:character, story: @story, location: taproom, fullname: "Nell Cawsand", x: 2, y: 6)

    exporter = WorldSeed::Exporter.new(@story)
    exporter.document

    assert_empty exporter.warnings.grep(/thing_with_|thing_positioned_|thing_outside_|part-placed/)
  end
end
