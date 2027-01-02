# Loads a checked-in world into the database. Offline and idempotent: no model
# call, no API key, no network, and running it twice leaves exactly what running
# it once left.
#
# Idempotency is on natural keys, never on `id` -- ids differ on every load:
#
#   Story      title                     (the file's identity; keep them unique)
#   Universe   the story's universe      (the table has no natural key of its own)
#   Race       (universe, name)          unique index; `monstrous` is written on
#                                        every load, in both directions
#   Character  (story, fullname)         unique index; `stats` is the file's own
#                                        answer for a body, re-asserted like a
#                                        placement and left alone when absent.
#                                        `hostile` is written on every load, in
#                                        both directions, like `absent`; so is
#                                        `called`, and an absent key is no name
#   Location   (story, name), then the    case-insensitively first, matching
#              place and the box          Location::Generator#find_location; then
#                                        on WorldSeed.natural_key, which
#                                        recognizes a room the FILE renamed; then
#                                        on the place and the box a file draws a
#                                        room in, which recognizes one the ENGINE
#                                        renamed -- and only for a row this file
#                                        names nowhere else.
#                                        WorldSeed.find_location owns all three.
#                                        `danger` is written on every load,
#                                        in both directions, and an absent key is
#                                        Location::SAFE
#   Connection (location, connected)     unique index, written both ways -- and
#                                        a mobile room's doorway is matched on
#                                        ARITY as well, because the world's own
#                                        mechanic moves the far end of it
#   Item       (story, name)             NOT (owner, name): an item moves, and a
#                                        world that has been played has items
#                                        somewhere other than where the file
#                                        puts them. Keying on the owner would
#                                        re-seed a dropped daybook as a second
#                                        daybook; keying on the story finds the
#                                        one that exists and puts it back. On
#                                        WorldSeed.natural_key after that, for
#                                        the same reason a location is. `bulk`
#                                        is written on every load, in both
#                                        directions, and an absent key is
#                                        Item::HANDY; `fragility` likewise, and
#                                        an absent key is Item::STURDY;
#                                        `material` likewise, and an absent
#                                        key is none (unknown). A
#                                        FIXTURE (`holds:`) and a row a kit
#                                        wrote (`kit_key:`) are matched in
#                                        their own ROOM instead: a fixture
#                                        never moves and a kit's names repeat
#                                        from room to room by design, so every
#                                        study may have its desk
#   Scene      (story, is_opening)       the story's one opening arrival, which
#                                        is the only Scene that is world rather
#                                        than progress -- see WorldSeed::Exporter
#   Mechanic   (story, name)             unique index; a world's own laws are
#                                        world data, so they are seeded with it
#   Quest      (story, title)            unique index; a world's own ARC is
#                                        world data on exactly the terms its
#                                        laws are. Its steps key on (quest,
#                                        position) and its outcomes on (quest,
#                                        name), and the whole block is
#                                        RE-ASSERTED -- a step the file drops is
#                                        deleted, because an arc is a shape
#                                        rather than an accumulation. What is
#                                        NOT re-asserted is any playthrough's
#                                        beats: those are progress
#   WorldEvent (story, source, summary)  ONLY the `schedule:` block -- a row
#                                        saying a thing WILL happen, which is
#                                        world data. The LOG of what already
#                                        did is not, is never exported, and is
#                                        never touched here. An unfired
#                                        seeded row the file has dropped is
#                                        deleted; a FIRED one stays, because
#                                        that one is history
#
# RE-SEEDING A WORLD SOMEBODY HAS PLAYED, which is what this file's rules are
# actually about. The captain re-seeds his long-lived development database to
# pick up a file change and then keeps playing the same stories for days, so
# "add and never look" is not a tidiness problem here: it is how one world came
# to hold two supply closets with the office opening onto both, and how a
# nightly connection shuffle came to be re-asserted as a SECOND doorway off
# every mobile lane.
#
# THE RULE IS: RECONCILE WHAT THE FILE CAN PROVE, SAY OUT LOUD WHAT IT CANNOT,
# AND DELETE NOTHING. Three reconciliations, and each one is a fact the file
# already carries rather than a guess:
#
#   A RENAMED ROW IS THE SAME ROW. Identity is `WorldSeed.natural_key`, one
#   step wider than the written name -- case, whitespace and a leading article
#   are not part of it -- so editing "Supply Closet" to "The Supply Closet"
#   renames the row that exists instead of creating a second one beside it.
#   Locations and items both; the file's spelling wins, which is the same
#   "the file re-asserts itself" rule the placements follow.
#
#   AND A ROOM OF A PLACE IS THE SAME ROOM AT THE SAME COORDINATES, whatever it
#   has come to be called -- BUT ONLY WHERE THIS DOCUMENT NAMES NO OTHER ROOM
#   THAT ROW COULD BE. That is the half of the rule above the written name
#   cannot reach: `Location::RoomName` names a room of a laid-out place when
#   somebody first walks into it, so a stub the file declares as
#   `The Custom House room 1` can be a row called `the counting room` by the
#   time the file is loaded over it again -- a rename nothing about the two
#   strings could recognize, and the row's name appears nowhere in the file.
#   A row the file DOES name is that declaration's, and the coordinates have
#   nothing to add: without that limit, which of two declarations got the played
#   row came down to which of them the document happened to list first.
#   `WorldSeed.find_location` has the argument in full.
#
#   AND THE FILE'S SPELLING WINS EXCEPT OVER A NUMBER. The one exception to the
#   two rules above, and the only place in this file where the document does not
#   get the last word: a placeholder is PROVISIONAL, so a file still carrying
#   `The Custom House room 1` for a row somebody has named is not asserting a
#   name and does not overwrite one. `WorldSeed.keeps_its_own_name?` carries
#   what putting the number back would cost -- a room realized under its number
#   is never offered a name again.
#
#   A DOORWAY THE WORLD'S OWN MECHANIC MOVED HAS NOT GONE MISSING.
#   `WorldMechanic::ShuffleConnections` repoints the anchored end of every
#   mobile <-> anchored edge and preserves each room's degree, so a file edge
#   whose pair is no longer on record is USUALLY not a missing doorway but a
#   moved one. Where the mobile end already carries every doorway the file
#   gives it, the file's pair is left unwritten and said so. Which anchored
#   place a mobile room has come to rest against is progress, like
#   `last_run_at` and `last_protagonist_visit`, and the file deliberately
#   carries none of those.
#
#   WHAT IT CANNOT PROVE IS A RENAME NO NORMALIZED NAME RECOGNIZES OF A ROOM
#   WITH NO BOX -- "The Supply Closet" edited to "The Broom Cupboard" is, to
#   any loader, a room that does not exist yet. (A room of a place is the box
#   rule above, whoever wrote the two names.) Nothing in the file says which room it replaced,
#   and merging two rooms on a guess would destroy play rather than duplicate
#   it. So the loader creates the new row, and WARNS: `#warnings` names every
#   location and item a re-seed created in a story that has been played, and
#   points at `rake game:doctor`, which reports the pair it can recognize
#   (`duplicate_locations`, `duplicate_items`,
#   `mobile_location_over_its_seeded_arity`) with a safe repair.
#
# It still adds and updates and never deletes: a row play created is never
# touched. `rake game:delete` plus `bin/rails db:seed` is the clean rebuild.
#
# AND SINCE THE CAPTAIN'S RULING OF 2026-09-04, "a row play created" is a whole
# LAYER rather than a judgement call. Every playthrough holds its own copy of
# the world's things (`Item::Snapshot`), and this loader writes the world layer
# and only the world layer -- `Item.templates` in `#find_item` and
# `#find_renamed_item`, `playthrough: nil, template: nil` on every row it saves.
# So re-asserting the file can no longer take a thing out of somebody's hands
# mid-game: it puts the world's own row back and leaves every game alone.
class WorldSeed::Loader
  class InvalidWorld < StandardError; end

  # THE WHOLE OF WHAT `characters[].stats` IS: the level, the hit die and the
  # three abilities, read off `Character::ABILITIES` rather than named again so
  # the file's shape and the record's cannot come to disagree about what a body
  # is. All five together or none -- see `#validate_stats!` and `#stat_block`.
  STAT_KEYS = [ "level", "hit_die", *Character::ABILITIES.map(&:to_s) ].freeze

  attr_reader :document, :source

  # THE CHECKED-IN WORLDS, AND THEN THE INSTALL'S OWN (`WorldSeed.extra_files`,
  # empty unless `EXTRA_WORLDS_DIR` names a directory), each loaded the same way.
  def self.load_all(io: $stdout)
    (WorldSeed.files + WorldSeed.extra_files).map do |path|
      loader = new(WorldSeed.parse(File.read(path)), source: path, lay_out: true)
      story = loader.load!
      io&.puts "Seeded world #{story.title.inspect} (story ##{story.id}, #{story.locations.count} locations, #{story.characters.count} characters)"
      loader.reconciled.each { |line| io&.puts "  reconciled: #{line}" }
      loader.warnings.each { |line| io&.puts "  WARNING: #{line}" }
      story
    end
  end

  def self.load_file(path)
    new(WorldSeed.parse(File.read(path)), source: path, lay_out: true).load!
  end

  # `lay_out: true` IS A CHECKED-IN WORLD BEING SEEDED (`.load_all`,
  # `.load_file`, a sweep walk of one): its rooms standing on their own are
  # laid out as a generated world's are (`#lay_out_rooms!`). Everything else
  # loads exactly the rows its document carries -- a fork or a snapshot is a
  # copy, and the worlds a bench or a sweep script stands on pin a state.
  def initialize(document, source: nil, lay_out: false)
    @document = document
    @source = source
    @lay_out = lay_out
    @reconciled = []
    @warnings = []
  end

  # WHAT THE LOAD PUT RIGHT WITHOUT BEING TOLD, one line each: a row it
  # recognized under a new name, a doorway it left where the world's own
  # mechanic had moved it. Read after `#load!`, printed by `#load_all`, and
  # asserted by `WorldSeed::LoaderTest` -- a reconciliation that happened
  # silently would be indistinguishable from the accumulation it replaced.
  def reconciled
    @reconciled ||= []
  end

  # WHAT IT COULD NOT TELL APART, and the only half of a re-seed that is still
  # capable of leaving a world with two of something. Every entry is a row a
  # re-seed created in a story somebody has PLAYED, which is either a genuine
  # addition to the file or a rename no normalized name recognizes -- and
  # nothing in the file says which.
  def warnings
    @warnings ||= []
  end

  # Returns the Story. Everything happens in one transaction, so a file that
  # fails validation half way through leaves no partial world behind.
  def load!
    validate!

    # Read BEFORE anything is written, because both answers change the moment
    # `load_story!` saves: whether this is a re-seed at all, and whether the
    # world it is landing on has been played. Together they decide whether a
    # created row is worth warning about -- a first seed creates everything by
    # definition, and a world nobody has played can be dropped and rebuilt.
    @re_seeding = existing_story.present?
    @played = @re_seeding && played?(existing_story)

    Story.transaction do
      universe = load_universe!
      story = load_story!(universe)
      locations = load_locations!(story)
      load_containment!(locations)
      load_floors!(locations)
      load_towns!(locations)
      load_characters!(story, universe)
      # A keyed passage may name a floor item or someone's starting key.
      load_connections!(story, locations)
      # AFTER THE ROOMS, THEIR THINGS, THEIR PEOPLE AND THE CONNECTIONS, because
      # laying a room out gives each of them a spot, and a spot is drawn off
      # the door cells a room's ways out use (`Location::Placement.ways`).
      lay_out_rooms!(story) if @lay_out
      load_mechanics!(story)
      # AFTER THE GRAPH AND THE CAST, because every step names one of them by
      # natural key and binding is a lookup -- an arc loaded first would come
      # out entirely unbound and the doctor would report a world the file
      # actually specified completely.
      load_quests!(story)
      # AND WHAT THE WORLD HAS ALREADY DECIDED WILL HAPPEN. It names nothing, so
      # it could go anywhere; it goes beside the arc because a scheduled row and
      # a quest outcome's ramification are one stream (`WorldEvent`).
      load_schedule!(story)
      # Last, because it names a location AND a cast by natural key and both
      # have to exist first. It is written near the top of the FILE, where
      # somebody editing the prose will find it; load order and key order are
      # not the same thing.
      load_opening_scene!(story, locations)
      load_perception!(story, locations)
      story
    end
  end

  private

  def load_universe!
    universe = existing_story&.universe || Universe.new
    universe.assign_attributes(universe_document.except("races"))
    # Written on every load, so a file that stops naming a gravity takes it off.
    universe.gravity = universe_document["gravity"].presence
    universe.carrying = universe_document["carrying"].presence
    universe.technology_level = universe_document["technology_level"].presence

    races = universe_document.fetch("races").map do |attributes|
      race = universe.races.detect { |candidate| candidate.name == attributes.fetch("name") } ||
             universe.races.build(name: attributes.fetch("name"))
      race.description = attributes.fetch("description")
      # A UNIVERSE'S BESTIARY IS THE MONSTROUS HALF OF ITS OWN RACE LIST, and
      # `monstrous: true` is the file saying which half. Written in BOTH
      # DIRECTIONS on every load -- the shape `absent` has on a character rather
      # than the shape `mobile` has on a room -- so deleting the key from a file
      # and re-seeding takes the flag off the record. It has to run that way
      # round: leaving a stale `monstrous` on a race the file no longer marks
      # would keep a dangerous room drawing its people out of a pool the world
      # no longer has.
      race.monstrous = attributes["monstrous"] == true
      race
    end

    universe.save!
    # A RACE THAT ALREADY EXISTED AND CHANGED IS SAVED EXPLICITLY, and this line
    # is a fix rather than a flourish. `has_many` without `autosave: true` saves
    # the NEW records in a collection when the parent is saved and leaves the
    # changed ones exactly as they were on disk -- so before this, editing a
    # race's description in a seed file and re-seeding did nothing at all, and
    # `monstrous` would have inherited the same silence. It is the same "the
    # file re-asserts itself over a played world" rule every other loader here
    # keeps; races were the one table quietly outside it.
    races.each { |race| race.save! if race.changed? }
    universe
  end

  # HOW MANY PEOPLE AND THINGS THE STORY'S WORLD MAY HOLD, written in both
  # directions on every load: a file with no `limits:`, or with one of its two
  # keys absent, writes null, which is the ordinary limit
  # (`Character::Registry::MAX_PER_STORY`, `Item::Registry::MAX_PER_STORY`).
  # So deleting `limits:` and re-seeding restores the ordinary world rather
  # than keeping a limit no file says any more. `#validate_limits!` has refused
  # anything that is not a positive whole number.
  def load_story!(universe)
    story = existing_story || universe.stories.new
    limits = story_document["limits"] || {}
    story.assign_attributes(story_document.except("limits", "starting_stance"))
    story.assign_attributes(people_limit: limits["people"], things_limit: limits["things"],
                            perception_profile: story_document["perception_profile"])
    story.save!
    story
  end

  # Bind the file's natural room key after locations exist. The engine checks
  # the actual floor and heading; seeding never assigns state to an old game.
  def load_perception!(story, locations)
    stance = story_document["starting_stance"]
    if stance
      room = locations.fetch(stance.fetch("room"))
      stance = stance.merge("room" => room.id)
    end
    story.update!(starting_stance: stance)
    return if story.perception_profile.nil?

    Playthrough::Requests.build(:perception_initial, story: story.id, location: story.opening_location.id)
  rescue Playthrough::Requests::Unbuilt => e
    raise InvalidWorld, "#{where}: #{e.message}"
  end

  # The opening location is created first because Story#opening_location is the
  # story's lowest-id location. A file whose opening room is a stub would load
  # into a story the browser refuses to start, so that is rejected in #validate!.
  #
  # THE NAME IS NOW WRITTEN rather than excluded, which is what makes a rename
  # converge instead of accumulate: `find_location` recognizes the row under
  # its old spelling and this puts the file's spelling on it. The row keeps its
  # id, so its doorways, its scenes, its `last_protagonist_visit` and anybody
  # standing in it are all untouched -- which is the whole difference between
  # renaming the room and creating a second one beside it.
  #
  # EXCEPT WHERE THE FILE IS OFFERING A PLACEHOLDER AND THE ROW HAS A NAME, and
  # `WorldSeed.keeps_its_own_name?` is where the whole of that reasoning lives:
  # a number `Location::Interior` wrote is provisional, so a file still carrying
  # one is not asserting anything for the row's own name to lose. `#written_name`
  # is the one place the two answers are chosen between, so nothing downstream
  # of it has to know there were two.
  def load_locations!(story)
    location_documents.to_h do |attributes|
      name = attributes.fetch("name")
      location = find_location(story, name) || story.locations.new(name: name)
      written = written_name(location, attributes, name)
      note_rename("location", location, name, written: written)
      note_creation("location", name) unless location.persisted?
      # HOW DANGEROUS THE FILE SAYS THIS PLACE IS, written in both directions on
      # every load -- the shape `absent` and `hostile` have on a character
      # rather than the pass-through `mobile` has one key over, and the
      # difference is worth stating. A room's danger decides which pool the
      # people born in it are drawn from; a stale "dangerous" left on a row the
      # file no longer marks would keep the world writing monsters into a room
      # its author had made safe, and there would be no way to undo it from the
      # file. An absent key is `Location::SAFE`, which is the column's default
      # and what every room already written is.
      # AND HOW POPULATED THE FILE SAYS IT IS, written in both directions on
      # every load for `danger`'s reason one key up: a stale `a crowd` left on a
      # row the file no longer marks would go on writing people into a room its
      # author had emptied, with no way to undo it from the file. An absent key
      # is NIL AND NOT `nobody`, and the two are different -- nil is *nobody
      # picked a word*, which is the state the engine rolls one for, and
      # `nobody` is a file saying this place is empty. `Location::Population`'s
      # header has both, and the reason a seeded room usually notices neither:
      # the label is read when a room is REALIZED, and a seeded room that
      # carries a description was realized by its author.
      # AND WHAT THE PLACE DOES TO SOMEBODY STANDING IN IT, written in both
      # directions on every load for `danger`'s reason one key over: a stale
      # `flooded` left on a row the file no longer marks would go on costing
      # players hit points in a room its author had made safe, with no way to
      # undo it from the file. An absent key is NO HAZARD, which is what every
      # room already written is and what the nullable column says.
      # AND WHERE IN ITS PARENT IT SITS, IF THE FILE LAYS ONE OUT. Written in
      # both directions on every load for `danger`'s reason two keys up: a
      # stale box left on a row the file no longer lays out would go on putting
      # a room somewhere its author had taken it out of, with no way to undo it
      # from the file. An absent set of keys is NO INTERIOR, which is what every
      # room in every checked-in world is (the captain's fourth ruling of
      # 2026-09-06) and what the five nullable columns say.
      #
      # AND WHETHER IT IS A SANCTUARY, where nobody is born whatever its
      # population says (`Location#sanctuary`), written in both directions on
      # every load for `danger`'s reason: an absent key is false. Except on a
      # room a floor's layout made safe, which is the layout's and not the
      # file's (`#laid_out_sanctuary?`).
      #
      # `parent` IS EXCLUDED because it is a name and not a column: containment
      # is wired in `#load_containment!` after every room exists, since a file
      # may name a parent that is declared further down.
      # A paid but unfinished realization describes the state this file is
      # replacing. Cancel its receipt when reasserting a declared room, or a
      # later entry could replay old generated detail over the author's world.
      # Rooms this document does not declare retain their own progress.
      location.assign_attributes(
        attributes.except("opening", "items", "parent", "floor", "town")
                  .merge("name" => written, "danger" => attributes["danger"].presence || Location::SAFE,
                         "generation_checkpoint" => nil,
                         "population" => attributes["population"].presence,
                         "kind" => attributes["kind"].presence, "density" => attributes["density"].presence,
                         "hazard" => attributes["hazard"].presence, "hazard_die" => attributes["hazard_die"],
                         "surface" => attributes["surface"].presence,
                         "sanctuary" => attributes["sanctuary"] == true || laid_out_sanctuary?(location))
                  .merge(Location::Box::COLUMNS.to_h { |column| [ column, attributes[column] ] })
                  .merge(floor_footprint(location, attributes["floor"]))
                  .merge(town_footprint(location, attributes["town"]))
      )
      # A FLOOR IS BUILT BEFORE ITS PLACE IS SAVED, so the place may carry a
      # building's word (`Location#a_building_word_is_a_floors`); every key of
      # it is written in `#load_floors!`, once every place exists for its way
      # down to name. A place the file no longer marks a floor stops being one.
      if attributes.key?("floor")
        location.build_floor(rooms: attributes.dig("floor", "rooms")) if location.floor.nil?
      elsif location.floor
        location.floor = nil
      end
      location.save!
      load_items!(story, attributes["items"], character: nil, location: location)

      [ name, location ]
    end
  end

  # A SAFE ROOM A FLOOR'S LAYOUT WROTE, which a re-seed never unsets: the
  # engine marks it when it lays the floor out (its `realize.rs` `lay_out`),
  # once, and the file names no room of a floor (`#validate_floors!`), so
  # nothing in it can be the file's word on this one (VISION principle 7).
  def laid_out_sanctuary?(location)
    location.persisted? && location.sanctuary? && location.parent_location&.floor.present?
  end

  # A FLOOR'S FOOTPRINT, derived from its count (`Floor.footprint`) so it is a
  # place (`Location#place?`) before anybody walks into it -- and only while it
  # has no rooms. A laid-out floor keeps the footprint its rooms were laid out
  # in, whatever the file now says (VISION principle 7). Nothing for a
  # location that is not a floor, whose box is the file's own.
  def floor_footprint(location, floor)
    return {} if floor.nil? || retained_floor?(location.name)
    return { "width" => location.width, "depth" => location.depth } if location.persisted? && location.child_locations.exists?

    width, depth = Floor.footprint(Floor.room_count(floor["rooms"], down: floor["down"].present?))
    { "width" => width, "depth" => depth }
  end

  # EVERY FLOOR'S ROW, every key in both directions on every load: an absent
  # `danger`, `hazard`, `down` or `monster_level` writes nil, and an absent
  # `levels_up` writes false, and an absent `minutes` writes nil, an absent
  # `safe_rooms` writes 0 and an absent `healing:` writes 0, nil, nil. Its `guards` are
  # written on the characters (`#load_characters!`). AFTER every place exists, because
  # a way down names a floor the file may declare further down. A re-seed that
  # changes `rooms` after the floor is laid out changes this row only; the
  # rooms are never laid out again (`Floor`), and so never stocked again: a
  # supply row and a sanctuary the layout wrote are left as they are.
  def load_floors!(locations)
    by_key = locations.transform_keys { |name| WorldSeed.natural_key(name) }

    location_documents.each do |attributes|
      floor = attributes["floor"] or next
      down = floor["down"].presence&.then { |name| by_key.fetch(WorldSeed.natural_key(name)) }
      healing = floor["healing"] || {}
      locations.fetch(attributes.fetch("name")).floor.update!(rooms: floor["rooms"], danger: floor["danger"],
                                                              hazard: floor["hazard"], down_location: down,
                                                              monster_level: floor["monster_level"],
                                                              levels_up: floor["levels_up"] == true,
                                                              minutes: floor["minutes"],
                                                              safe_rooms: floor["safe_rooms"] || 0,
                                                              healing_count: healing["count"] || 0,
                                                              healing_name: healing["name"].presence,
                                                              healing_description: healing["description"].presence)
    end
  end

  # A LAID-OUT TOWN'S FOOTPRINT, which the engine wrote when it laid the town
  # out (sized from its street count, or the file's own when that held the
  # grid) and a re-seed never takes back: its streets were laid out in it
  # (VISION principle 7). Before then the file's own footprint, or none, is
  # written as any location's is. Nothing for a location that is not a town.
  def town_footprint(location, town)
    return {} if town.nil? || !location.persisted? || !location.child_locations.with_a_box.exists?

    { "width" => location.width, "depth" => location.depth }
  end

  # EVERY TOWN'S ROW, both keys in both directions on every load: an absent
  # `square` writes false. A place the file no longer marks a town stops being
  # one. A re-seed that changes either key after the town is laid out changes
  # this row only; its streets and lots are never laid out again, and
  # `rake game:doctor` reads the row against them.
  #
  # NOT LAID OUT HERE. The engine lays a town out on its own connection
  # (`Engine::lay_out_towns`), which cannot see the rows this transaction has
  # not committed; the post-pull step (`Update::Steps::LayOutTowns`) or the
  # turn somebody first walks into the town does it, from the same seed, to
  # the same rows.
  def load_towns!(locations)
    location_documents.each do |attributes|
      location = locations.fetch(attributes.fetch("name"))
      town = attributes["town"]
      if town.nil?
        location.town&.destroy!
        location.association(:town).reset
        next
      end

      row = location.town || location.build_town
      row.update!(streets: town_streets(town), square: town_square(town))
      load_plan!(row, town["plan"], locations)
    end
  end

  # A TOWN'S DESIGNED PLAN, rewritten whole from the file -- until the town is
  # laid out. Then its strips are its streets and its plots carry the stretch
  # each fronts and the lot dealt onto it, which the engine wrote once, so a
  # re-seed leaves the plan as it was laid out (VISION principle 7), as it
  # leaves the streets; `rake game:doctor` reads the rows against each other.
  # A town the file gives no plan has none. A laid-out town with no plan rows
  # yet -- a fresh load of an export, whose streets the file carries -- is
  # given the file's, so the export loads back as the plan it was.
  def load_plan!(town, plan, locations)
    return if town.laid_out? && town.strips.exists?

    town.plots.delete_all
    town.strips.delete_all
    return if plan.nil?

    by_key = locations.transform_keys { |name| WorldSeed.natural_key(name) }
    rectangle = ->(row) { row.slice("x", "y", "width", "depth") }
    plan["strips"].each_with_index do |strip, index|
      town.strips.create!(rectangle.call(strip).merge(position: index, kind: strip["kind"], name: strip["name"],
                                                      street: strip["street"]))
    end
    Array(plan["plots"]).each_with_index do |plot, index|
      building = plot["building"].presence&.then { |name| by_key.fetch(WorldSeed.natural_key(name)) }
      town.plots.create!(rectangle.call(plot).merge(position: index, strip: plot["strip"], side: plot["side"],
                                                    door_x: plot.dig("door", 0), door_y: plot.dig("door", 1),
                                                    kind: plot["kind"], building: building))
    end
    town.strips.reset
    town.plots.reset
  end

  # A ROOM THE FILE LEAVES STANDING ON ITS OWN IS LAID OUT BY THE RULE A
  # GENERATED ONE IS, so a fresh seed and a database brought up to date
  # (`Update::Steps::LayOutRooms`) agree: a box at the origin of its own plane
  # sized from its sort by the engine (`Playthrough::RustEngine.own_box`), and
  # a spot as the world rolls one (`Location::Placement.in_the_world`) for each
  # of its loose things and people the file did not place -- what the engine's
  # `layout::lay_out` writes, done here in the load's own transaction because
  # the engine's connection cannot see rows it has not committed. A file that
  # lays a room out keeps its own numbers. Every roll is seeded on the story
  # and the row, so a re-seed writes the same answer again.
  #
  # A TOWN IS NOT ONE OF THEM, though it stands on its own with no footprint
  # until it is laid out: its streets are laid out inside it instead
  # (`load_towns!`), as the engine's `layout::lay_out` skips it.
  def lay_out_rooms!(story)
    story.locations.reload.each do |room|
      next if room.parent_location_id.present? || room.interior? || room.box.present?
      next if room.town.present?

      room.update!(Playthrough::RustEngine.own_box(room))
      unplaced = ->(record) { record.x.nil? || record.y.nil? }
      loose = Item.templates.where(location: room, character_id: nil, within_id: nil).select(&unplaced)
      people = story.characters.where(location: room, is_protagonist: false).select(&unplaced)
      (loose + people).each { |record| record.update!(Location::Placement.in_the_world(room, record)) }
    end
  end

  # WHAT IS INSIDE WHAT, and it is a SECOND PASS on purpose: a file may put a
  # room before the place that contains it, and a loader that wired containment
  # while it created rows would be holding the file to an ordering nothing else
  # in the format asks for. `#load_connections!` one method down is a second
  # pass for exactly the same reason.
  #
  # WRITTEN IN BOTH DIRECTIONS, like the box the parent is the frame for:
  # deleting a `parent` key from a file and re-seeding takes the room back out
  # of the building. Without that, a room could be put inside something and
  # never taken out again from the file, which is the failure every "both
  # directions" comment in this file is about.
  #
  # MATCHED ON `WorldSeed.natural_key`, which is the key every other cross
  # reference in this file resolves on, so "the Rusted Anchor" and "Rusted
  # Anchor" name one place. `#validate_boxes!` has already refused a `parent`
  # that names a room the file does not declare, so the lookup cannot miss.
  def load_containment!(locations)
    by_key = locations.transform_keys { |name| WorldSeed.natural_key(name) }

    location_documents.each do |attributes|
      location = locations.fetch(attributes.fetch("name"))
      parent = attributes["parent"]
      wanted = parent.present? ? by_key.fetch(WorldSeed.natural_key(parent)) : nil
      next if location.parent_location_id == wanted&.id

      location.update!(parent_location: wanted)
    end
  end

  # Both directions, from one entry. See WorldSeed::Exporter's comment on why
  # the file holds an unordered pair.
  #
  # AN EDGE THE FILE DECLARES AND THE RECORDS NO LONGER HAVE IS NOT
  # AUTOMATICALLY A MISSING DOORWAY. `WorldMechanic::ShuffleConnections`
  # repoints the anchored end of every mobile <-> anchored edge, deleting the
  # old row and writing a new one, and it preserves every room's degree while
  # doing it. So on a world whose nights have run, the file's pair is gone and
  # a DIFFERENT pair off the same mobile room is there instead -- and writing
  # the file's pair back gives the room a second doorway that the mechanic then
  # reports as having moved on a later night. That is the phantom
  # "Mournwell Lane now opens onto X instead of Y" the captain read.
  #
  # So a shufflable file edge is written only where the mobile end is SHORT of
  # the doorways the file gives it. `#moved_doorways` does the counting; the
  # rest of this method is what it always was.
  def load_connections!(story, locations)
    @story = story
    @edges = connection_documents.map do |attributes|
      from, to = attributes.fetch("between").map { |name| locations.fetch(name) }
      { attributes: attributes, from: from, to: to }
    end

    on_record, absent = @edges.partition { |edge| edge_on_record?(edge) }
    on_record.each { |edge| write_edge!(edge) }

    budget = moved_doorways(absent)
    absent.each do |edge|
      mobile = mobile_end(edge)
      if mobile && budget[mobile.id].to_i.positive?
        budget[mobile.id] -= 1
        reconciled << "left #{mobile.name.inspect} opening where the world put it rather than re-writing the file's " \
                      "doorway to #{other_end(edge, mobile).name.inspect} -- it already leads every way out the file gives it, " \
                      "and #{shuffle_mechanic.name.inspect} moves the far end of those"
        next
      end

      write_edge!(edge)
    end
  end

  # BOTH ROWS, AND THE HAZARD ON EXACTLY ONE OF THEM.
  #
  # `hazard_from:` names the room you are LEAVING when the hazard is paid, and
  # it is the one piece of new seed-format shape the whole hazard design needs:
  # `between:` is an unordered pair (see `WorldSeed::Exporter`), so there is
  # otherwise no way for a file to say which of the two directions costs
  # something. The row whose `location` is that room carries the key and the
  # die; the other row is written with NEITHER -- explicitly nil rather than
  # left alone, so a re-seed that moves a hazard to the other direction takes it
  # off the first, exactly as `#load_locations!` clears a room's.
  #
  # A ONE-WAY HAZARD IS NOT A ONE-WAY EXIT: both rows are still written and both
  # still lead both ways. See `LocationConnection::HAZARDS`.
  def write_edge!(edge)
    attributes = edge.fetch(:attributes)
    values = attributes.slice("distance", "travel_method")
    values["barrier"] = attributes["barrier"].presence || "open"
    values["key_template"] = find_item(@story, attributes["key_template"]) if attributes["key_template"].present?
    values["key_template"] ||= nil
    hazard_from = attributes["hazard_from"].presence

    [ [ edge[:from], edge[:to] ], [ edge[:to], edge[:from] ] ].each do |(origin, destination)|
      connection = LocationConnection.find_or_initialize_by(location: origin, connected_location: destination)
      hazardous = hazard_from.present? && WorldSeed.natural_key(origin.name) == WorldSeed.natural_key(hazard_from)
      connection.assign_attributes(
        values.merge("hazard" => hazardous ? attributes["hazard"] : nil,
                     "hazard_die" => hazardous ? attributes["hazard_die"] : nil)
      )
      connection.save!
    end
  end

  def edge_on_record?(edge)
    LocationConnection.where(location: edge[:from], connected_location: edge[:to])
                      .or(LocationConnection.where(location: edge[:to], connected_location: edge[:from]))
                      .exists?
  end

  # HOW MANY DOORWAYS OFF EACH MOBILE ROOM THE WORLD HAS ALREADY MOVED, as
  # `{ location id => count }`, and it is a count rather than a pairing because
  # a permutation does not leave one behind: the mechanic's arrangement says
  # which anchored place each doorway has come to rest against, and the file
  # only ever said how many there are.
  #
  #   wanted  the doorways the file gives this mobile room, out of the edges it
  #           declares with exactly one mobile end
  #   present the doorways the records give it -- the same directional rows
  #           `ShuffleConnections#anchor_edges` shuffles
  #
  # `present - (wanted - absent)` is what the room has that the file did not
  # name: the doorways the mechanic moved. Nothing is skipped where that is
  # zero or negative, so a genuinely missing edge is still written, a file that
  # ADDS a doorway to a mobile room still gets it, and a world whose nights
  # have never run reconciles nothing at all.
  def moved_doorways(absent)
    return {} if shuffle_mechanic.nil? || shuffle_mechanic.last_run_at.nil?

    absent_by_mobile = absent.filter_map { |edge| mobile_end(edge)&.id }.tally

    absent_by_mobile.to_h do |id, absent_count|
      wanted = shufflable_file_edges.count { |edge| mobile_end(edge)&.id == id }
      present = LocationConnection.where(location_id: id, connected_location_id: anchored_ids).count

      [ id, [ present - (wanted - absent_count), absent_count ].min ]
    end
  end

  # The world's own connection shuffle, or nil. Read rather than assumed:
  # leaving a file edge unwritten is only honest where something in the world
  # is entitled to have moved it, and this mechanic is the only such thing.
  def shuffle_mechanic
    return @shuffle_mechanic if defined?(@shuffle_mechanic)

    @shuffle_mechanic = @story.world_mechanics.find_by(kind: "shuffle_connections")
  end

  # Every file edge with exactly one mobile end -- the ones the mechanic moves.
  # Read off the rows just saved by `#load_locations!`, so the file's `mobile`
  # flags are what decides it either way.
  def shufflable_file_edges
    @shufflable_file_edges ||= @edges.select { |edge| mobile_end(edge) }
  end

  def mobile_end(edge)
    mobile = [ edge[:from], edge[:to] ].select(&:mobile?)
    mobile.one? ? mobile.first : nil
  end

  def other_end(edge, one)
    edge[:from] == one ? edge[:to] : edge[:from]
  end

  def anchored_ids
    @anchored_ids ||= @story.locations.where(mobile: false).pluck(:id)
  end

  # WHERE THE FILE PUTS THEM, and `location` is the key that carries it.
  #
  # A world's cast is world data exactly as its items are, so the file is the
  # writer: `Character.present_in` is the closed set `talk` resolves against,
  # and until it had a source a seeded world's people existed nowhere and could
  # only be spoken to in whichever room the opening arrival's cast happened to
  # name. The Salt Assizes is the case that named it -- its premise is Neb
  # Halloran chained to the tide post, and nothing recorded him there.
  #
  # THE KEY IS OPTIONAL AND AN ABSENT ONE MEANS NOWHERE, which is a real state
  # and is left alone rather than guessed at: `rake game:doctor` reports a
  # seeded character the file did not place.
  #
  # `absent: true` IS THE FILE SAYING IT MEANT THAT. A missing key still means
  # "nobody has said where they are" and is still reported; the marker says
  # "nowhere, and that is the story", which is what `The Unrecorded Hour` has
  # always meant about Perrin Lasco. It writes `characters.deliberately_absent`
  # and `#validate!` refuses the pair with a `location`, because a file cannot
  # mean both. Written on every load in both directions -- `absent: true` sets
  # it, an absent key clears it -- so deleting the marker from the file and
  # re-seeding takes it off the record, exactly as the placements, the
  # connections and the items re-assert themselves over a played world.
  #
  # It is written straight rather than
  # through `Character::Registry` for the same reason the items above it are
  # written straight -- a seed file IS the decision, so the registry's "do not
  # move somebody who is already somewhere" rule would make re-seeding unable
  # to put a played world's cast back where the file says they belong. That is
  # the same "the file re-asserts itself over a played world" rule the
  # connections and the items already follow.
  #
  # A GUARD IS THE ONE EXCEPTION. A floor's `guards:` writes `posted_to` on
  # each of them, and nil on everybody else, in both directions on every load.
  # Before the floor is laid out the file's `absent: true` is written as for
  # anybody. Once it has rooms, the engine has stood the guard in its way-down
  # room -- once, for the world -- and never will again, so re-asserting
  # nowhere would leave them nowhere for good: their `location`,
  # `deliberately_absent` and spot are left as they stand.
  def load_characters!(story, universe)
    posts = guard_posts(story)

    character_documents.each do |attributes|
      race = universe.races.detect { |candidate| candidate.name == attributes.fetch("race") }
      character = SameName.first(story.characters, attributes.fetch("fullname"), :fullname) ||
                  story.characters.new(fullname: attributes.fetch("fullname"))
      where = attributes["location"].presence && find_location(story, attributes["location"])
      posted_to = posts.find { |name, _| SameName.same?(name, attributes.fetch("fullname")) }&.last
      stood = posted_to&.child_locations&.exists? && !retained_floor?(posted_to.name)

      character.assign_attributes(
        attributes.except("race", "items", "location", "absent", "stats", "hostile", "called")
                  .merge(race: race, location: where, deliberately_absent: attributes["absent"] == true,
                         posted_to: posted_to,
                         # WHAT THE PLAYER CALLS THIS PERSON ("mother"), and
                         # the file is the decision: written in both
                         # directions on every load, like `hostile` below, so
                         # deleting a word from the file and re-seeding takes
                         # it off the record. Stripped and each once.
                         called: called_names(attributes),
                         # WHETHER THIS PERSON ATTACKS THE PARTY, and the file
                         # is the decision -- so a hand-authored world can hold
                         # a tame beast of a monstrous race as easily as a
                         # hostile one of a people. Written in both directions
                         # on every load, like `absent` above and for the same
                         # reason: deleting `hostile: true` from a file and
                         # re-seeding disarms the monster, and a flag that only
                         # ever went one way would make that impossible.
                         #
                         # THE DERIVED RULE IS NOT APPLIED HERE.
                         # `Character.hostile_by_default?` is the answer for
                         # somebody the ENGINE writes, where there is nobody to
                         # ask; a file has already been asked.
                         hostile: attributes["hostile"] == true,
                         **stat_block(attributes))
                  # AND WHERE IN THE ROOM THEY STAND, written in both directions
                  # for the reason the box keys and the items' own pair are:
                  # deleting the keys from a file and re-seeding takes the person
                  # out of that corner again. An absent pair is unplaced.
                  .merge(Location::Spot::COLUMNS.to_h { |column| [ column, attributes[column] ] })
                  .then { |written| stood ? written.except(:location, :deliberately_absent, *Location::Spot::COLUMNS) : written }
      )
      character.save!

      load_items!(story, attributes["items"], character: character, location: nil)
    end
  end

  # A character's `called:`, as the list `Character#called` holds: each name
  # stripped, a repeat dropped. `#validate_called!` has already refused a
  # shape that is not a list of names.
  def called_names(attributes)
    Array(attributes["called"]).map(&:strip).uniq
  end

  # `{ guard's name => the floor's place }`, from every floor's `guards:`.
  def guard_posts(story)
    location_documents.each_with_object({}) do |attributes, posts|
      Array(attributes.dig("floor", "guards")).each { |guard| posts[guard] = find_location(story, attributes.fetch("name")) }
    end
  end

  # WHAT THE FILE SAYS THIS BODY IS, and the file is the decision -- the same
  # rule `location` and `absent` above are under. `characters[].stats` carries
  # `level`, `hit_die` and the three abilities; `Character` validates every one
  # of them against its own tables, so a hit die of 7 or a strength of 19 is
  # refused rather than loaded.
  #
  # AN ABSENT KEY IS NOT A ROLL. A file that says nothing about a body leaves
  # all five columns exactly as they are -- which for a fresh row is nil, a
  # state `rake game:doctor` reports and `rake game:backfill_stat_blocks` fills
  # in. It is deliberately NOT rolled here, for the reason every other absent
  # key in this loader is left alone: a re-seed must not quietly rewrite a world
  # every time somebody edits a different part of the file, and a hand-authored
  # world that wants a particular body says so.
  #
  # THE FILE RE-ASSERTS ITSELF over a played world when the key IS there,
  # exactly as the placements and the items do. Lowering somebody's hit die
  # under a game in progress is legitimate and leaves that game's condition row
  # above its new maximum, which `rake game:doctor` reports
  # (`hp_above_maximum`) with a safe repair. Editing an ability disturbs nothing
  # at all: no playthrough row is derived from one, because `Character#max_hp`
  # has no ability term in it.
  def stat_block(attributes)
    stats = attributes["stats"]
    return {} unless stats.is_a?(Hash)

    STAT_KEYS.to_h { |key| [ key.to_sym, stats[key] ] }.compact
  end

  # THE THINGS IN THE WORLD, on whichever side of `Item`'s place rule they sit:
  # `place` is `character:` for something somebody is holding and `location:`
  # for something lying in a room, and the other half is written nil so that
  # re-seeding cannot leave an item in two places at once.
  #
  # IT WRITES THE WORLD LAYER AND NEVER AN INSTANCE, and since the captain's
  # ruling of 2026-09-04 that is the whole of what "the file re-asserts itself
  # over a played world" now means. A seed file describes a WORLD: what a room
  # was built holding, what a person was written carrying. Every playthrough
  # takes its own copy of that at first contact (`Item::Snapshot`), and those
  # copies are the games in progress -- so a re-seed that reached into them
  # would take a thing out of somebody's hands mid-game to put it back on a
  # shelf that already has one. `playthrough: nil` and `template: nil` are
  # written on every leg to say it in the row.
  #
  # WHAT THAT COSTS, stated: an already-copied instance keeps the description
  # the file gave it when the party first walked in, so editing a room's item
  # text reaches every game that has not been there yet and no game that has.
  # That is inherent in copying and it is the right way round -- the alternative
  # is a file edit rewriting what a player is holding.
  #
  # A PROTAGONIST'S ITEMS ARE THE STORY'S STARTING INVENTORY. They stay held by
  # the protagonist row, in the world layer, and every playthrough of the world
  # begins with a COPY of each in the PARTY'S own hands --
  # `Story#starting_inventory` and `Item::Snapshot#of_the_party!` have the
  # argument. So the file keeps writing exactly what it wrote before and the
  # meaning of the row is what changed: world data rather than one shared pair
  # of hands.
  #
  # Items under a LOCATION are what a HAND-WRITTEN world carries so that
  # anything in it is takeable. A generated room furnishes itself now
  # (`Item::Registry`, written at realization), so this is no longer the only
  # way a thing gets onto a floor -- but a seeded room is realized by the file
  # rather than by a model call, so what is lying in one is whatever the file
  # says and nothing else. The registry leaves seeded rooms alone.
  #
  # MATCHED ON (story, name), NOT ON THE OWNER, because a template can still
  # move: `rake game:backfill_items` puts one back where a pre-layer take
  # carried it off from, and a hand-edited database can put one anywhere.
  # Keying on the owner would look for the daybook in the hands the file puts it
  # in, not find it, and seed a second one. Keying on the story finds the one
  # that exists and puts it back where the file says it belongs -- the same rule
  # the connections already follow.
  #
  # A FIXTURE AND WHAT LIES ON IT. `holds:` makes a row a fixture -- `Item`'s
  # header -- fixed in place and `immovable` whatever else the file says, and
  # `within:` names the fixture in the same room a thing lies on or in, with
  # `how` read off what that fixture holds (in a `hollow` one, on anything
  # else). Fixtures are written first so a thing can name one. Both are written
  # in both directions on every load, `bulk`'s rule: a row the file no longer
  # marks goes back to being a portable thing on the floor.
  def load_items!(story, documents, **place)
    fixtures, things = Array(documents).partition { |attributes| attributes["holds"].present? }
    (fixtures + things).each do |attributes|
      name = attributes.fetch("name")
      item = find_item(story, name, attributes, place[:location]) || Item.new(name: name)
      note_rename("item", item, name)
      note_creation("item", name) unless item.persisted?
      # HOW HARD THE FILE SAYS THIS THING IS TO SHIFT, written in both
      # directions on every load -- `locations.danger`'s shape one table over
      # and for its argument: a stale `immovable` left on a row the file no
      # longer marks would keep the thing unthrowable for ever with no way to
      # undo it from the file. An absent key is `Item::HANDY`, which is the
      # column's default and what almost everything is. `fragility` is written
      # the same way, and an absent key is `Item::STURDY`, which never breaks;
      # so is `material`, and an absent key is none, which is unknown.
      # AND WHERE IN THE ROOM THE FILE LAYS IT, written in both directions on
      # every load -- the box keys' own rule on `locations` and its reason: a
      # stale position left on a row the file no longer places would keep the
      # thing in a corner its author had moved it out of, with no way to undo it
      # from the file. An absent pair is UNPLACED, which is what every row in
      # every checked-in world is (`Location::Spot`).
      fixture = attributes["holds"].present?
      within = attributes["within"].presence && room_item(place[:location], attributes["within"])
      # AND THE FLOOR THE FILE SAYS IT TAKES UP, `footprint: [width, depth]`
      # in paces, written in both directions on the same rule: an absent key
      # is none, which takes the engine's kits table's footprint for its
      # piece, or one pace by one (`Item#footprint`).
      width, depth = attributes["footprint"]
      item.assign_attributes(
        attributes.except("within", "footprint")
                  .merge("name" => name,
                         "footprint_width" => width,
                         "footprint_depth" => depth,
                         "bulk" => fixture ? Item::IMMOVABLE : attributes["bulk"].presence || Item::HANDY,
                         "tier" => fixture ? Item::FIXTURE : Item::PORTABLE,
                         "holds" => attributes["holds"].presence,
                         "kit_key" => attributes["kit_key"].presence,
                         "within" => within,
                         "how" => within && (within.holds == "hollow" ? "in" : "on"),
                         "fragility" => attributes["fragility"].presence || Item::STURDY,
                         "material" => attributes["material"].presence,
                         "use_kind" => attributes["use_kind"].presence || "ordinary",
                         "combustible" => attributes["combustible"] == true,
                         "wear" => attributes["wear"].presence,
                         "worn" => attributes["worn"] == true,
                         "supply" => attributes["supply"],
                         "disposition" => "intact",
                         playthrough: nil, template: nil, **place)
                  .merge(Location::Spot::COLUMNS.to_h { |column| [ column, attributes[column] ] })
      )
      item.save!
    end
  end

  # ONE OF THE WORLD'S OWN ROWS of this story by name: held by one of its people
  # or lying anywhere in it, and those are a template's only two places.
  #
  # `.templates` IS THE WHOLE GUARD. Every playthrough holds a copy of the
  # world's things under the same name, so a search that could return one would
  # re-assert the file onto one player's row -- putting the daybook back on the
  # shelf out of somebody's hands, while the world's own daybook stayed wherever
  # it was. Before the layer split the carried leg had to be searched, because a
  # room item a player was holding WAS the world's only row; it is not any more,
  # and searching it now would be the defect rather than the fix.
  #
  # `#find_renamed_item` is the last resort and it is the same statement one
  # step wider: a row the file has renamed is still that row.
  #
  # NEVER A FLOOR'S SUPPLY (`Item#supply`): the layout wrote it and no file
  # names it, so a file thing that shares its name is another thing, and a
  # re-seed never writes, moves or removes one.
  def find_item(story, name, attributes = {}, location = nil)
    if attributes["supply"].present?
      return location.items.templates.where(supply: attributes["supply"]).detect { |item| SameName.same?(item.name, name) }
    end

    return room_item(location, name) if location && (attributes["holds"].present? || attributes["kit_key"].present?)

    by_name = Item.where(name: name, supply: nil).templates

    by_name.where(character_id: story.characters.select(:id))
           .or(by_name.where(location_id: story.locations.select(:id)))
           .first ||
      find_renamed_item(story, name)
  end

  # THE SAME ITEM UNDER THE NAME THE FILE USED TO GIVE IT. Without this, an
  # item whose name was edited -- a capital letter is enough -- is a row that
  # does not exist yet, and the world ends up with two of it: the captain's
  # database held two `Ward Office 12 daybook` rows in the protagonist's hands
  # for exactly this reason.
  #
  # `.templates` AGAIN, and here it replaces a rule rather than adding one. This
  # used to search all three legs in `#find_item`'s own order and prefer a row
  # with no playthrough on it, because a seeded protagonist item is the story's
  # starting inventory and every playthrough carries a copy of it under the same
  # name -- so finding a copy first would rename one player's row and leave the
  # world's own row spelt the old way. Since the layer split the world's own
  # rows are the only ones this can see at all, so the preference has nothing
  # left to choose between: what it was guarding against is now unreachable.
  #
  # A COPY KEEPS THE NAME IT WAS COPIED WITH, which is the same trade the
  # descriptions make one method up: a file edit reaches every game that has not
  # met the thing yet and no game that has. `items.template_id` is what still
  # ties them together, so `rake game:doctor` reads the copy as this
  # playthrough's copy of the renamed row rather than as a stray.
  def find_renamed_item(story, name)
    key = WorldSeed.natural_key(name)

    Item.in_story(story).templates.where(supply: nil).detect { |item| WorldSeed.natural_key(item.name) == key }
  end

  # ONE OF THE WORLD'S OWN ROWS LYING IN THIS ROOM, by the natural key: how a
  # fixture and a kit's row are found, and how `within:` names a fixture.
  def room_item(location, name)
    return nil if location.nil? || !location.persisted?

    key = WorldSeed.natural_key(name)
    location.items.templates.where(supply: nil).order(:id).detect { |item| WorldSeed.natural_key(item.name) == key }
  end

  # A world's own laws: which fixed Ruby operation runs on which cadence, and the
  # in-fiction reason. `kind` and `cadence` are keys into `WorldMechanic::KINDS`
  # and `::CADENCES`, so the file supplies parameters and never behaviour --
  # which places move is `locations[].mobile`, loaded with the locations above.
  #
  # `last_run_at` is deliberately absent from the file. It is a mechanic's
  # progress through a story, not part of the world, and a seeded `last_run_at`
  # would tell a fresh database that nights it has never played had already
  # happened.
  def load_mechanics!(story)
    mechanic_documents.each do |attributes|
      name = attributes.fetch("name")
      mechanic = story.world_mechanics.find_by(name: name) || story.world_mechanics.new(name: name)
      mechanic.assign_attributes(attributes.except("name"))
      mechanic.save!
    end
  end

  # THE WORLD'S OWN ARC, and it is world data on exactly the terms the mechanics
  # above are: a seed file says where this story is going, and no player ever
  # writes a row in any of the three tables (`EngineSweep::Invariants#quest_unmoved`).
  #
  # RE-ASSERTED WHOLE, WHICH IS DIFFERENT FROM EVERY OTHER LOADER HERE AND
  # DELIBERATE. Locations, items and characters are RECONCILED and never
  # deleted, because a played world has rows the file cannot prove anything
  # about -- somebody moved them. An arc has no such rows: a step is a
  # statement the file makes, and a step the file has stopped making is not a
  # beat somebody walked, it is a plot point the author took out. Leaving it
  # would give a re-seeded world an arc nobody can finish, which is exactly the
  # defect this whole slice exists to prevent. What a PLAYER did -- their beats
  # and their ending -- is `playthrough_beats` and `playthrough_endings`, is
  # never in the file, and is never touched here.
  #
  # AND BINDING IS THE SAME SIDE EFFECT IT IS EVERYWHERE ELSE. A step names a
  # place, a person or a thing and this looks it up in the story that was just
  # loaded, through `Quest::Binder` -- the one statement of what a step will
  # take, so a seeded arc and a generated one bind under one rule. A file may
  # legitimately name something it does not declare: that is an UNBOUND step,
  # which is a state the doctor reports rather than a file that will not load.
  def load_quests!(story)
    by_title = {}

    # THE ARCS WITH NO PARENT FIRST, so a side quest's parent is on the records
    # before it is named. `#validate_quests!` has already refused a `parent:`
    # that names nothing, so this cannot silently orphan one.
    quest_documents.sort_by { |attributes| attributes["parent"].present? ? 1 : 0 }.each do |attributes|
      title = attributes.fetch("title")
      quest = story.quests.find_by(title: title) || story.quests.new(title: title)
      quest.assign_attributes(
        premise: attributes.fetch("premise"),
        status: attributes["status"].presence || "open",
        # A SIDE QUEST IS A CHILD (`Quest`), and `contributes` is a separate
        # question the file may answer about one: whether finishing it moves
        # the main arc. Absent means yes, which is what a side quest usually is.
        parent_quest: by_title[attributes["parent"]],
        contributes: attributes.key?("contributes") ? attributes["contributes"] == true : true,
        origin: "seeded"
      )
      quest.save!
      by_title[title] = quest

      load_quest_steps!(quest, Array(attributes["steps"]))
      load_quest_outcomes!(quest, Array(attributes["outcomes"]))
    end
  end

  # THE BEATS, IN THE ORDER THE FILE LISTS THEM -- `position` is the index and
  # not a key the file writes, for the reason a connection is written once as an
  # unordered pair: a number a person has to keep in step with a list is a
  # number a person gets wrong, and the list already says the order.
  def load_quest_steps!(quest, documents)
    documents.each_with_index do |attributes, index|
      position = index + 1
      step = quest.steps.find_by(position: position) || quest.steps.new(position: position)
      step.assign_attributes(
        summary: attributes.fetch("summary"),
        trigger_kind: attributes.fetch("trigger"),
        target_name: attributes["target"],
        teaser: attributes["teaser"],
        minutes: attributes["minutes"],
        # `companion:` -- the person who has to be with the player when the
        # step's own trigger is met, by `fullname`, in the story this file
        # just loaded. `#validate_one_quest_step!` has refused a name with no
        # such character.
        companion: (quest.story.characters.find_by(fullname: attributes["companion"]) if attributes["companion"].present?)
      )
      # THE TARGET IS RE-RESOLVED ON EVERY LOAD, in both directions: a file that
      # renames a step's target unbinds the row it used to point at and binds
      # the one it now names. Without that, editing `target:` in a played world
      # would leave the arc pointing where it used to.
      step.target = nil
      step.bound_at = nil
      step.save!

      bind_quest_step!(quest.story, step)
    end

    quest.steps.where.not(position: 1..documents.size).destroy_all
  end

  # THE ENDINGS. Several per quest -- the captain's note of 2026-09-06 -- keyed
  # on `name`, which is the short label a person writes and re-asserts one
  # under. `default: true` marks the one the world was born with; a file that
  # marks none leaves `Quest#default_outcome` reading the first, and one that
  # marks two is reported by `rake game:doctor` rather than refused halfway
  # through a load.
  def load_quest_outcomes!(quest, documents)
    names = documents.map { |attributes| attributes.fetch("name") }

    documents.each do |attributes|
      name = attributes.fetch("name")
      ramification = attributes["ramification"] || {}
      outcome = quest.outcomes.find_by(name: name) || quest.outcomes.new(name: name)
      outcome.assign_attributes(
        summary: attributes.fetch("summary"),
        is_default: attributes["default"] == true,
        # `when:` IS THE RULE THAT SELECTS THIS ENDING, out of
        # `Quest::Outcome::CONDITIONS`, and absent means *the default falls
        # through to me* -- see that class. Spelled `when` in the file because
        # that is the English of it; the column is `condition`, which is what a
        # closed table of them is called everywhere else in this app.
        condition: attributes["when"],
        minutes: attributes["minutes"],
        # `while_alive`'s two: the beat, by its place in the `steps:` list --
        # the same number `#load_quest_steps!` gives it -- and the person, by
        # `fullname`, looked up in the story this file just loaded.
        step_position: attributes["beat"],
        character: (quest.story.characters.find_by(fullname: attributes["alive"]) if attributes["alive"].present?),
        ramification_summary: ramification["summary"],
        ramification_minutes: ramification["after_minutes"]
      )
      outcome.save!
    end

    quest.outcomes.where.not(name: names).destroy_all
  end

  # WHAT THIS WORLD HAS ALREADY DECIDED WILL HAPPEN -- the captain's Call 8 of
  # 2026-09-06, *"a bomb is going to go off or a volcano is going to explode 1
  # week in the future"*, as world data. A file supplies the hour and the
  # sentence; the engine supplies the firing (`Story#catch_up_world!`), which is
  # `WorldMechanic`'s own doctrine applied to a one-off instead of to a cadence.
  #
  # KEYED ON THE SENTENCE, because that is the only thing a person writes about
  # one: there is no name and no position, and `after_minutes` is a number
  # somebody may well tune between two loads.
  #
  # AN UNFIRED ROW THE FILE HAS STOPPED DECLARING GOES, on `#load_quests!`'
  # reasoning: a schedule is a statement the file makes, and a statement it has
  # withdrawn is a catastrophe the author took out. A row that has ALREADY FIRED
  # STAYS, and that is the one difference: it is no longer a schedule, it is
  # history, and history is not the file's to retract.
  def load_schedule!(story)
    summaries = schedule_documents.map { |attributes| attributes.fetch("summary") }

    schedule_documents.each do |attributes|
      summary = attributes.fetch("summary")
      event = story.world_events.from_a_world_file.find_by(summary: summary) ||
              story.world_events.new(summary: summary, source: WorldEvent::SEEDED)
      # THE HOUR IS COUNTED FROM THE STORY'S OWN BEGINNING, never from whenever
      # the file was loaded: a world re-seeded a month later has the same bomb
      # at the same hour, which is `Quest::Binder`'s `at: story.start_time` rule
      # for the same reason.
      event.assign_attributes(occurred_at: story.start_time,
                              scheduled_for: story.start_time + attributes.fetch("after_minutes").minutes)
      event.save!
    end

    story.world_events.from_a_world_file.pending.where.not(summary: summaries).destroy_all
  end

  # THE ROW THIS STEP NAMES, IF THE WORLD HAS ONE. Through `Quest::Binder`, so
  # the name rule is stated once for every path that binds an arc. Story time
  # is the story's own `start_time`: a seeded arc was bound when the world was
  # written, not when somebody happened to load the file.
  def bind_quest_step!(story, step)
    return if step.time_passed? || step.target_name.blank?

    record = case step.trigger_kind
    when "reach_location" then WorldSeed.find_location(story, step.target_name)
    when "speak_to" then SameName.first(story.characters, step.target_name, :fullname)
    when "hold_item" then find_item(story, step.target_name)
    end

    Quest::Binder.bind!(record, at: story.start_time) if record
  end

  # The story's opening arrival: the moment the player is standing in when they
  # start, narrated once at world-building time so nobody waits on a model call
  # for the first screen of the game.
  #
  # Matched on `(story, is_opening)` -- a Scene has no natural key of its own and
  # a story has exactly one opening, which Scene validates. `story_timestamp`
  # comes from the story's `start_time` rather than from the file: the opening
  # arrival happens at the moment the story begins, by definition.
  #
  # Creating it does NOT stamp `Location#last_protagonist_visit` (Scene skips the
  # after_create for an opening). Seeding a world is not somebody standing in a
  # room; `PlaythroughsController#create` stamps it when a player actually
  # arrives, and without that skip the first walk back into the opening room
  # would be narrated as a return after however long the file had been on disk.
  def load_opening_scene!(story, locations)
    attributes = opening_scene_document

    scene = story.scenes.find_by(is_opening: true) || story.scenes.new(is_opening: true)
    scene.assign_attributes(
      location: locations.fetch(attributes.fetch("location")),
      description: attributes.fetch("description"),
      summary: attributes["summary"],
      story_timestamp: story.start_time
    )
    scene.characters = Array(attributes["characters"]).map do |fullname|
      SameName.first(story.characters, fullname, :fullname)
    end
    scene.save!

    # The caller keeps this Story object and reads straight back out of it --
    # `rake game:export` on a freshly loaded world does exactly that -- so the
    # has_one has to see the row just written rather than the nil it would have
    # cached on the way in.
    story.association(:opening_scene).reload
    scene
  end

  # Everything checked here is a mistake a hand-edit can make. The point is to
  # name the mistake rather than let it surface as a validation error three
  # records later, or -- worse -- as a world that loads and cannot be played.
  def validate!
    format = document["format"]
    raise InvalidWorld, "#{where}: unknown format #{format.inspect}; this loader understands #{WorldSeed::FORMAT}" unless format == WorldSeed::FORMAT

    openings = location_documents.select { |attributes| attributes["opening"] }
    raise InvalidWorld, "#{where}: exactly one location must be marked `opening: true` (found #{openings.size})" unless openings.one?
    raise InvalidWorld, "#{where}: the opening location #{openings.first.fetch("name").inspect} must be realized, or the story cannot be played" unless openings.first["detail_level"] == "realized"

    # ON THE NATURAL KEY rather than on the downcased name, because that is now
    # the key a re-seed matches a row under: two rooms the loader could not tell
    # apart would make a rename ambiguous, and it would pick one of them.
    names = location_documents.map { |attributes| attributes.fetch("name") }
    duplicates = names.group_by { |name| WorldSeed.natural_key(name) }.select { |_, group| group.size > 1 }.values
    if duplicates.any?
      raise InvalidWorld, "#{where}: these location names are one name to a re-seed (WorldSeed.natural_key): " \
                          "#{duplicates.map { |group| group.join(" / ") }.join("; ")}"
    end

    in_rooms = location_documents.map { |attributes| Array(attributes["items"]) }
    matched_in_room = ->(item) { item["holds"].present? || item["kit_key"].present? || item["supply"].present? }
    item_names = (character_documents.flat_map { |attributes| Array(attributes["items"]) } + in_rooms.flatten)
                 .reject(&matched_in_room).map { |item| item.fetch("name") }
    duplicates = item_names.group_by { |name| WorldSeed.natural_key(name) }.select { |_, group| group.size > 1 }.values
    if duplicates.any?
      raise InvalidWorld, "#{where}: these item names are one name to a re-seed (WorldSeed.natural_key): " \
                          "#{duplicates.map { |group| group.join(" / ") }.join("; ")} -- an item is matched on " \
                          "(story, name), so two of a name are one item"
    end
    # A FIXTURE OR A KIT'S ROW IS MATCHED IN ITS ROOM, so one of a name is all
    # a room may hold -- and one of a name there is what the closed sets need.
    in_rooms.each do |items|
      duplicates = items.map { |item| item.fetch("name") }.group_by { |name| WorldSeed.natural_key(name) }
                        .select { |_, group| group.size > 1 }.values
      next if duplicates.none? { |group| items.any? { |item| matched_in_room.call(item) && group.include?(item.fetch("name")) } }

      raise InvalidWorld, "#{where}: these item names are one name in one room (WorldSeed.natural_key): " \
                          "#{duplicates.map { |group| group.join(" / ") }.join("; ")} -- a fixture and a kit's row " \
                          "are matched on (room, name)"
    end

    validate_perception!
    validate_limits!
    validate_inscriptions!
    validate_bulks!
    validate_fixtures!
    validate_footprints!
    validate_fragilities!
    validate_materials!
    validate_surfaces!
    validate_gravity!
    validate_carrying!
    validate_technology_level!
    validate_physical_parameters!
    validate_dangers!
    validate_populations!
    validate_kinds!
    validate_towns!
    validate_floors!
    validate_hazards!
    validate_boxes!
    validate_positions!

    connection_documents.each do |attributes|
      pair = Array(attributes["between"])
      raise InvalidWorld, "#{where}: a connection needs `between: [a, b]`, got #{pair.inspect}" unless pair.size == 2
      unknown = pair - names
      raise InvalidWorld, "#{where}: connection #{pair.join(" <-> ")} names a location the file does not declare: #{unknown.join(", ")}" if unknown.any?
    end

    race_names = universe_document.fetch("races").map { |attributes| attributes.fetch("name") }
    character_documents.each do |attributes|
      race = attributes.fetch("race")
      raise InvalidWorld, "#{where}: character #{attributes.fetch("fullname").inspect} has race #{race.inspect}, which this universe does not have" unless race_names.include?(race)

      # A whereabouts pointing at a room the file does not declare is the one
      # mistake this key can make, and it is silent: the character loads with
      # no location and the room they were meant to be standing in is empty.
      # `location` is deliberately not required -- nowhere is a real state and
      # `rake game:doctor` reports it -- so only a WRONG name is refused.
      standing = attributes["location"]

      # NOWHERE ON PURPOSE AND STANDING IN A ROOM is a file that means both
      # things at once, and the record cannot hold both -- `absent: true` is an
      # assertion that nobody can be offered this person to talk to, and a
      # `location` is an assertion that they are in the closed set for that
      # room. Refused here rather than resolved, because which one the author
      # meant is not derivable.
      if attributes["absent"] == true && standing.present?
        raise InvalidWorld, "#{where}: character #{attributes.fetch("fullname").inspect} is `absent: true` and also placed in " \
                            "#{standing.inspect} -- `absent` means nowhere on purpose, so the two cannot both be true"
      end

      validate_stats!(attributes)
      validate_hostility!(attributes)
      validate_desires!(attributes)
      validate_called!(attributes)

      next if standing.blank? || names.any? { |name| SameName.same?(name, standing) }

      raise InvalidWorld, "#{where}: character #{attributes.fetch("fullname").inspect} is placed in #{standing.inspect}, " \
                          "which this file does not declare as a location"
    end

    validate_opening_scene!(names, openings.first.fetch("name"))
    validate_mechanics!
    validate_quests!
    validate_schedule!
  end

  # EVERYTHING A HAND-EDITED ARC CAN GET WRONG, named here rather than surfacing
  # three records later -- `#validate_mechanics!`'s rule, one table over.
  #
  # WHAT IS DELIBERATELY NOT CHECKED: whether a step's `target` is something
  # this file declares. An UNBOUND step is a legal and expected state -- it is
  # the whole point of the arc's two states (`Quest::Step`) -- and a generated
  # world is born full of them. `rake game:doctor` is what says a world's arc
  # has outrun its rows; a loader that refused one could not load a world the
  # generator wrote.
  def validate_quests!
    titles = quest_documents.map { |attributes| attributes.fetch("title") }
    duplicates = titles.group_by { |title| title }.select { |_, group| group.size > 1 }.keys
    raise InvalidWorld, "#{where}: two quests are called #{duplicates.join(", ")}; a quest is keyed on (story, title)" if duplicates.any?

    # ONE MAIN ARC PER STORY, which `Quest#single_main_arc_per_story` also
    # refuses -- here as well because the record's error names a column and
    # this one names the file and the two quests, which is what somebody
    # editing YAML needs.
    mains = quest_documents.reject { |attributes| attributes["parent"].present? }.map { |attributes| attributes.fetch("title") }
    raise InvalidWorld, "#{where}: #{mains.join(" and ")} both read as the main arc; a story has one, and a side quest names its `parent:`" if mains.size > 1

    quest_documents.each do |attributes|
      parent = attributes["parent"]
      next if parent.blank? || titles.include?(parent)

      raise InvalidWorld, "#{where}: quest #{attributes.fetch("title").inspect} names `parent: #{parent.inspect}`, which this file does not declare"
    end

    quest_documents.each do |attributes|
      title = attributes.fetch("title").inspect
      status = attributes["status"].presence || "open"
      unless Quest::STATUSES.include?(status)
        raise InvalidWorld, "#{where}: quest #{title} has `status: #{status.inspect}`; there is: #{Quest::STATUSES.join(", ")}"
      end

      steps = Array(attributes["steps"])
      raise InvalidWorld, "#{where}: quest #{title} has no steps; an arc with no beats is one nobody can start" if steps.empty?

      steps.each_with_index { |step, index| validate_one_quest_step!(title, step, index + 1) }
      validate_quest_outcomes!(title, Array(attributes["outcomes"]), steps: steps.size)
    end
  end

  def validate_one_quest_step!(title, attributes, position)
    where_it_is = "quest #{title} step #{position}"
    trigger = attributes["trigger"]
    unless Quest::TRIGGERS.include?(trigger)
      raise InvalidWorld, "#{where}: #{where_it_is} has `trigger: #{trigger.inspect}`; there is: #{Quest::TRIGGERS.join(", ")}"
    end

    raise InvalidWorld, "#{where}: #{where_it_is} has no `summary`, which is the one line the narrator is told" if attributes["summary"].blank?

    if trigger == "time_passed"
      minutes = attributes["minutes"]
      unless minutes.is_a?(Integer) && minutes.positive?
        raise InvalidWorld, "#{where}: #{where_it_is} is `time_passed` and needs `minutes:` as a whole number of story minutes, got #{minutes.inspect}"
      end
      raise InvalidWorld, "#{where}: #{where_it_is} is `time_passed` and cannot also name a `target`" if attributes["target"].present?
    else
      raise InvalidWorld, "#{where}: #{where_it_is} is `#{trigger}` and needs a `target:` -- the name the arc waits for" if attributes["target"].blank?
      raise InvalidWorld, "#{where}: #{where_it_is} is `#{trigger}` and cannot carry `minutes:`" if attributes["minutes"].present?
    end

    companion = attributes["companion"]
    return if companion.blank? || character_documents.any? { |character| character["fullname"] == companion }

    raise InvalidWorld, "#{where}: #{where_it_is} names `companion: #{companion.inspect}`, who is not a character of this file"
  end

  # AN ARC WITH NO ENDING IS AN ARC NOTHING CAN FINISH, which is the fourth of
  # the captain's five properties. Refused in the FILE rather than only reported
  # by the doctor, because a hand-authored world is a decision: nobody writes
  # three beats and means for them to lead nowhere.
  def validate_quest_outcomes!(title, documents, steps:)
    raise InvalidWorld, "#{where}: quest #{title} has no outcomes; reaching its last step would end nothing" if documents.empty?

    names = documents.map { |attributes| attributes.fetch("name") }
    duplicates = names.group_by { |name| name }.select { |_, group| group.size > 1 }.keys
    raise InvalidWorld, "#{where}: quest #{title} has two outcomes called #{duplicates.join(", ")}" if duplicates.any?

    documents.each do |attributes|
      raise InvalidWorld, "#{where}: quest #{title} outcome #{attributes.fetch("name").inspect} has no `summary`" if attributes["summary"].blank?

      validate_one_quest_outcome!(title, attributes, steps: steps)
    end

    defaults = documents.count { |attributes| attributes["default"] == true }
    return if defaults == 1

    raise InvalidWorld, "#{where}: quest #{title} marks #{defaults} outcomes `default: true`; exactly one is the ending the world was born with"
  end

  # THE RULE THAT SELECTS ONE ENDING, and the number and the ramification that
  # go with it. Refused in the FILE for `#validate_quest_outcomes!`' reason: a
  # hand-authored ending is a decision, and a misspelt `when:` that loaded
  # quietly would be an ending nobody could ever reach and nobody would notice
  # until the doctor said so a month later.
  #
  # A MISSING `when:` IS NOT AN ERROR. It is what the DEFAULT is, and on a
  # non-default outcome it is a world with an ending nothing selects -- legal,
  # reported by `rake game:doctor` (`outcome_nothing_can_reach`), and the state
  # every world with a second ending was in before conditions existed.
  def validate_one_quest_outcome!(title, attributes, steps:)
    name = attributes.fetch("name").inspect
    where_it_is = "quest #{title} outcome #{name}"
    condition = attributes["when"]

    if condition.present? && !Quest::Outcome::CONDITIONS.key?(condition)
      raise InvalidWorld, "#{where}: #{where_it_is} has `when: #{condition.inspect}`; there is: #{Quest::Outcome::CONDITIONS.keys.join(", ")}"
    end

    if condition.present? && attributes["default"] == true
      raise InvalidWorld, "#{where}: #{where_it_is} is `default: true` and also names `when: #{condition.inspect}`; " \
                          "the default is the ending an arc falls through to, which is what having no rule means"
    end

    if Quest::Outcome::NEEDS_MINUTES.include?(condition)
      minutes = attributes["minutes"]
      unless minutes.is_a?(Integer) && minutes.positive?
        raise InvalidWorld, "#{where}: #{where_it_is} is `when: #{condition}` and needs `minutes:` as a whole number of story minutes, got #{minutes.inspect}"
      end
    elsif attributes["minutes"].present?
      raise InvalidWorld, "#{where}: #{where_it_is} carries `minutes:` and `when: #{condition.inspect}` takes no number"
    end

    validate_one_life!(where_it_is, condition, attributes, steps: steps)
    validate_one_ramification!(where_it_is, attributes["ramification"])
  end

  # `while_alive`'S BEAT AND PERSON, both or neither, and both things this file
  # says: a beat is a place in its own `steps:` list and a person one of its own
  # `characters:`. A name that matched nobody would load as an ending no game
  # could reach, which is the misspelt `when:` again.
  def validate_one_life!(where_it_is, condition, attributes, steps:)
    if condition == "with_you"
      raise InvalidWorld, "#{where}: #{where_it_is} is `when: with_you` and takes no `beat:`; it is the last beat" if attributes.key?("beat")

      alive = attributes["alive"]
      return if character_documents.any? { |character| character["fullname"] == alive }

      raise InvalidWorld, "#{where}: #{where_it_is} is `when: with_you` and needs `alive:` as the fullname of one of this " \
                          "file's characters, got #{alive.inspect}"
    end

    unless Quest::Outcome::NEEDS_A_LIFE.include?(condition)
      if attributes.key?("beat") || attributes.key?("alive")
        raise InvalidWorld, "#{where}: #{where_it_is} carries `beat:` or `alive:` and `when: #{condition.inspect}` takes neither"
      end

      return
    end

    beat = attributes["beat"]
    unless beat.is_a?(Integer) && beat.between?(1, steps)
      raise InvalidWorld, "#{where}: #{where_it_is} is `when: #{condition}` and needs `beat:` as the number of one of its " \
                          "#{steps} steps, got #{beat.inspect}"
    end

    alive = attributes["alive"]
    return if character_documents.any? { |character| character["fullname"] == alive }

    raise InvalidWorld, "#{where}: #{where_it_is} is `when: #{condition}` and needs `alive:` as the fullname of one of this " \
                        "file's characters, got #{alive.inspect}"
  end

  # ONE SCHEDULED ROW AN ENDING PUTS ON THE STREAM: an hour and a sentence, both
  # or neither. `Quest::Outcome` refuses a half-written one too; this is the
  # message somebody editing YAML needs, which names the file and the ending.
  def validate_one_ramification!(where_it_is, document)
    return if document.nil?

    raise InvalidWorld, "#{where}: #{where_it_is} has a `ramification:` that is not a mapping" unless document.is_a?(Hash)

    minutes = document["after_minutes"]
    unless minutes.is_a?(Integer) && minutes.positive?
      raise InvalidWorld, "#{where}: #{where_it_is}'s `ramification:` needs `after_minutes:` as a whole number of story minutes, got #{minutes.inspect}"
    end

    return if document["summary"].present?

    raise InvalidWorld, "#{where}: #{where_it_is}'s `ramification:` has no `summary`, which is the whole of what the scheduled row says"
  end

  # WHAT THIS WORLD HAS ALREADY DECIDED WILL HAPPEN -- Call 8's bomb, as world
  # data. Two keys and nothing else: the sentence, which is also the row's
  # identity, and how long after the story opens it comes due.
  def validate_schedule!
    summaries = schedule_documents.map do |attributes|
      raise InvalidWorld, "#{where}: a `schedule:` entry is not a mapping" unless attributes.is_a?(Hash)

      summary = attributes["summary"]
      raise InvalidWorld, "#{where}: a `schedule:` entry has no `summary`, which is what the event says and how it is keyed" if summary.blank?

      minutes = attributes["after_minutes"]
      unless minutes.is_a?(Integer) && minutes.positive?
        raise InvalidWorld, "#{where}: scheduled event #{summary.inspect} needs `after_minutes:` as a whole number of story minutes, got #{minutes.inspect}"
      end

      summary
    end

    duplicates = summaries.group_by { |summary| summary }.select { |_, group| group.size > 1 }.keys
    return if duplicates.none?

    raise InvalidWorld, "#{where}: two scheduled events say #{duplicates.map(&:inspect).join(", ")}; a scheduled event is keyed on its own sentence"
  end

  # A BODY THE ENGINE COULD NEVER HAVE ROLLED, caught here rather than three
  # records later. `Character` validates the same two columns inside the
  # transaction, so a file with the fault never loads either way -- but the
  # record's error names a column and this one names the file and the person,
  # which is what somebody editing YAML needs. Same reason the inscriptions are
  # checked here.
  #
  # A PARTIAL BLOCK IS REFUSED TOO, and it is refused as ONE thing: a `stats:`
  # key is all five of `STAT_KEYS` or it is not there. `Character#max_hp` needs
  # the level and the die, `Character#check` needs the three abilities, and a
  # mapping carrying some of them is a key that looks as though it said
  # something and did not. The record refuses the two halves separately
  # (`#a_stat_block_is_whole`, `#abilities_are_whole`); the FILE is held to the
  # whole sheet, because a hand-authored world is the decision and a
  # half-authored one is an editing slip.
  def validate_stats!(attributes)
    stats = attributes["stats"]
    return if stats.nil?

    who = attributes.fetch("fullname").inspect
    unless stats.is_a?(Hash) && stats.keys.sort == STAT_KEYS.sort
      raise InvalidWorld, "#{where}: character #{who} has `stats: #{stats.inspect}` -- it is a mapping of " \
                          "#{STAT_KEYS.map { |key| "`#{key}`" }.join(", ")}, and all of them together or none"
    end

    unless Character::LEVELS.include?(stats["level"])
      raise InvalidWorld, "#{where}: character #{who} has level #{stats["level"].inspect}; " \
                          "a level is #{Character::LEVELS.first}..#{Character::LEVELS.last}"
    end

    unless Character::HIT_DICE.include?(stats["hit_die"])
      raise InvalidWorld, "#{where}: character #{who} has hit die #{stats["hit_die"].inspect}; " \
                          "the engine rolls one of #{Character::HIT_DICE.join(", ")}"
    end

    validate_abilities!(who, stats)
  end

  # AN ABILITY THE ENGINE COULD NEVER HAVE ROLLED. 3d6 cannot come up 2 or 19,
  # so `Character::ABILITY_RANGE` is the roll's own bounds and a number outside
  # it came from somewhere that is not the engine.
  def validate_abilities!(who, stats)
    Character::ABILITIES.each do |ability|
      score = stats[ability.to_s]
      next if Character::ABILITY_RANGE.include?(score)

      raise InvalidWorld, "#{where}: character #{who} has #{ability} #{score.inspect}; an ability is " \
                          "#{Character::ABILITY_RANGE.first}..#{Character::ABILITY_RANGE.last}, which is what 3d6 rolls"
    end
  end

  # A FOE WITH NO BODY, caught here rather than the first time somebody swings
  # at it. `characters.hostile` says this person attacks the party, and a fight
  # is arithmetic over `Character#max_hp` -- so a hostile character with no
  # `stats` is a monster nothing can hurt and that can never be hurt back. The
  # record allows it (both stat columns are nullable, because a database older
  # than them is a real state), and `rake game:doctor` reports one it finds
  # (`hostile_without_a_stat_block`); a FILE is held to the stronger rule,
  # because a hand-authored world is the decision and this one is an editing
  # slip. Same reasoning as `#validate_stats!`, one key over.
  def validate_hostility!(attributes)
    return unless attributes["hostile"] == true
    return if attributes["stats"].is_a?(Hash)

    raise InvalidWorld, "#{where}: character #{attributes.fetch("fullname").inspect} is `hostile: true` with no " \
                        "`stats` -- a foe needs a body, because a fight is arithmetic over its hit points"
  end

  # WHAT THE PLAYER CALLS THIS PERSON, a list of names: `called: [mother, ma]`.
  # A bare word (`called: mother`) or a blank in the list is an editing slip,
  # named here with the person rather than surfacing as a validation error on
  # the column -- and a number would otherwise be a name nobody can type.
  def validate_called!(attributes)
    called = attributes["called"]
    return if called.nil?
    return if called.is_a?(Array) && called.all? { |name| name.is_a?(String) && name.present? }

    raise InvalidWorld, "#{where}: character #{attributes.fetch("fullname").inspect} has `called: #{called.inspect}`; " \
                        "it is a list of the names the player calls them, such as `called: [mother]`"
  end

  # WHAT THIS PERSON IS AFTER, CHECKED THE WAY THE STATS ARE.
  #
  # SIX INDEPENDENT KEYS AND NOT AN ALL-OR-NOTHING BLOCK, which is where this
  # parts company with `#validate_stats!`. The five stat keys are one body and
  # half a body is a row `Character` refuses to save; these six are six facts,
  # each nullable on its own, and a file that gives somebody the four sentences
  # and no label is holding a true and loadable thing. What a file may NOT do
  # is give somebody a label the engine has no column of its table for, or a
  # sentence longer than the generators are allowed to write -- both of those
  # are editing slips that would otherwise surface as a validation error three
  # records later.
  #
  # THE PROSE LIMIT IS THE WHOLE-SHEET GENERATOR'S and not the realization
  # path's: a hand-authored world is written by a person with room to think,
  # and holding a file to the tighter bound a room's own call is under would be
  # enforcing an economy the file does not pay.
  def validate_desires!(attributes)
    who = attributes.fetch("fullname").inspect

    Character::DESIRES.each do |field|
      written = attributes[field.to_s]
      next if written.blank? || written.to_s.length <= Character::DESIRE_LIMIT

      raise InvalidWorld, "#{where}: character #{who} has a `#{field}` of #{written.to_s.length} characters; " \
                          "one of the four is one sentence and the limit is #{Character::DESIRE_LIMIT}"
    end

    Character::PURSUIT_COLUMNS.each do |field|
      written = attributes[field.to_s]
      next if written.blank? || Character::PURSUIT_NAMES.include?(written)

      raise InvalidWorld, "#{where}: character #{who} has `#{field}: #{written.inspect}`; " \
                          "it is one of #{Character::PURSUIT_NAMES.join(", ")}, and what each one does is a table in code"
    end
  end

  # A DANGER THE ENGINE HAS NO TABLE FOR. `Location::DANGERS` is the closed set
  # of what a room may be -- the labels are what an author reads and the numbers
  # are what the engine rolls -- so a fifth word is a typo, and it is named here
  # with the file and the room rather than surfacing as a validation error on a
  # column. Same reason the stats and the inscriptions are checked here.
  def validate_dangers!
    location_documents.each do |attributes|
      danger = attributes["danger"]
      next if danger.blank? || Location::DANGERS.key?(danger)

      raise InvalidWorld, "#{where}: location #{attributes.fetch("name").inspect} has `danger: #{danger.inspect}`; " \
                          "there is: #{Location::DANGERS.keys.join(", ")}"
    end
  end

  # A POPULATION WORD THE ENGINE HAS NO BAND FOR. `Location::Population::BANDS`
  # is the closed set of how populated a place may be -- the labels are what an
  # author and a model read, the counts are what the engine rolls inside -- so a
  # fourth word is a typo, and it is named here with the file and the room for
  # `#validate_dangers!`'s reason one method up.
  #
  # A BLANK KEY IS NOT A TYPO and passes: it means the file does not say, which
  # is a real answer and the one every checked-in world gives. See
  # `#load_locations!` on why that is not the same as `nobody`.
  # A STORY LIMIT THE ENGINE COULD NOT READ AS ONE. The engine reads
  # `stories.people_limit` and `things_limit` as whole numbers, so a string,
  # a fraction, a boolean, zero or a negative is a mistake in the file, named
  # here; so is a key under `limits:` that is neither `people` nor `things`,
  # which would otherwise be dropped without a word.
  LIMIT_KEYS = %w[people things].freeze

  def validate_limits!
    limits = story_document["limits"]
    return if limits.nil?
    raise InvalidWorld, "#{where}: the story's `limits:` must be a map of #{LIMIT_KEYS.join(" and ")}, got #{limits.inspect}" unless limits.is_a?(Hash)

    unknown = limits.keys - LIMIT_KEYS
    raise InvalidWorld, "#{where}: the story's `limits:` has #{unknown.join(", ")}; there is: #{LIMIT_KEYS.join(", ")}" if unknown.any?

    limits.each do |key, value|
      next if value.nil? || (value.is_a?(Integer) && value.positive?)

      raise InvalidWorld, "#{where}: the story's `limits: #{key}` is #{value.inspect}; a limit is a whole number of #{key} above zero"
    end
  end

  # A FLOOR THE ENGINE COULD NOT LAY OUT AS THE FILE SAYS. `floor:` names the
  # four parameters this stage reads (`Floor`), and every one of them is
  # checked here with the file and the place, `#validate_limits!`'s rule: a
  # count outside `1..Floor::MOST_ROOMS`, a word outside
  # `Location::Parameters`' tables, or a way down that is not another floor
  # this one is joined to. A key this stage does not read is refused rather
  # than dropped; the later ones arrive with their stages.
  #
  # AND A FLOOR IS DRAWN BY THE ENGINE, NEVER BY THE FILE: its footprint is
  # derived from its count (`Floor.footprint`), its rooms are laid out the
  # first time anybody walks in, and it is a stub until then. So a floor
  # carrying a box column or a description, or a location the file puts
  # inside one, is a floor plan the engine would never read, and is refused.
  #
  # WHO STANDS ON IT (stage 3): `monster_level` is the level everybody the
  # engine births there is born at, a `Character::LEVELS` level; `guards`
  # names characters of this file the engine stands in the floor's way-down
  # room when it lays the floor out (`#validate_guards!`).
  #
  # WHETHER IT RAISES A LEVEL (stage 5): `levels_up: true` raises a game's
  # level by one the first time that game stands on the floor, and heals the
  # player to full (`Floor#levels_up`). `true` or `false`, nothing else.
  #
  # WHETHER IT FALLS (stage 6): `minutes` is how many story minutes after a
  # game first stands on the floor it gives way in that game (`Floor#minutes`).
  # A positive whole number, nothing else.
  #
  # WHAT IT IS STOCKED WITH (stage 7): `safe_rooms` rooms the engine lays out
  # safe, with nobody born in them, never the entry nor the way down, so at
  # most `rooms - 2`; and `healing:` (`count`, `name`, `description`), that
  # many healing things left lying one to a room, never the entry
  # (`Floor#safe_rooms`, `#healing_count`). Whole numbers from 0, and a
  # healing thing that is left has a name and a description.
  FLOOR_KEYS = %w[rooms danger hazard down monster_level guards levels_up minutes safe_rooms healing].freeze
  HEALING_KEYS = %w[count name description].freeze

  def validate_floors!
    floors = location_documents.select { |attributes| attributes.key?("floor") }
    by_key = floors.index_by { |attributes| WorldSeed.natural_key(attributes.fetch("name")) }

    floors.each do |attributes|
      floor = attributes["floor"]
      name = attributes.fetch("name").inspect
      raise InvalidWorld, "#{where}: location #{name}'s `floor:` must be a map of #{FLOOR_KEYS.join(", ")}, got #{floor.inspect}" unless floor.is_a?(Hash)

      unknown = floor.keys - FLOOR_KEYS
      raise InvalidWorld, "#{where}: location #{name}'s `floor:` has #{unknown.join(", ")}; there is: #{FLOOR_KEYS.join(", ")}" if unknown.any?

      rooms = floor["rooms"]
      unless rooms.is_a?(Integer) && rooms.between?(1, Floor::MOST_ROOMS)
        raise InvalidWorld, "#{where}: location #{name} has `floor: rooms: #{rooms.inspect}`; a floor is a whole number " \
                            "of rooms from 1 to #{Floor::MOST_ROOMS}"
      end
      if floor["down"].present? && rooms < 2
        raise InvalidWorld, "#{where}: location #{name} has a way down and `floor: rooms: #{rooms}`; the way down is " \
                            "never the entry, so a floor with one has at least 2 rooms"
      end

      { "danger" => Location::Parameters::DANGER.keys, "hazard" => Location::Parameters::HAZARDS }.each do |key, words|
        word = floor[key]
        next if word.nil? || words.include?(word)

        raise InvalidWorld, "#{where}: location #{name} has `floor: #{key}: #{word.inspect}`; there is: #{words.join(", ")}"
      end

      level = floor["monster_level"]
      unless level.nil? || (level.is_a?(Integer) && Character::LEVELS.include?(level))
        raise InvalidWorld, "#{where}: location #{name} has `floor: monster_level: #{level.inspect}`; a monster level is " \
                            "a character's level, #{Character::LEVELS.first}..#{Character::LEVELS.last}"
      end

      unless [ nil, true, false ].include?(floor["levels_up"])
        raise InvalidWorld, "#{where}: location #{name} has `floor: levels_up: #{floor["levels_up"].inspect}`; it is " \
                            "true or false"
      end

      minutes = floor["minutes"]
      unless minutes.nil? || (minutes.is_a?(Integer) && minutes.positive?)
        raise InvalidWorld, "#{where}: location #{name} has `floor: minutes: #{minutes.inspect}`; a floor falls a " \
                            "positive whole number of story minutes after a game first stands on it"
      end

      validate_supplies!(floor, name)

      drawn = (Location::Box::COLUMNS & attributes.keys).reject { |column| attributes[column].nil? }
      if drawn.any? && !(retained_floor?(attributes.fetch("name")) && (drawn - Location::Box::EXTENT).empty?)
        raise InvalidWorld, "#{where}: location #{name} is a floor and carries #{drawn.join(", ")}; a floor's footprint " \
                            "is derived from its rooms, and the engine lays them out"
      end
      unless attributes.fetch("detail_level", "stub") == "stub"
        raise InvalidWorld, "#{where}: location #{name} is a floor and is `detail_level: #{attributes["detail_level"].inspect}`; " \
                            "a floor is a stub until somebody walks into it and the engine lays it out"
      end

      validate_way_down!(attributes, by_key)
    end

    validate_guards!(floors)

    location_documents.each do |attributes|
      parent = attributes["parent"]
      next if parent.blank? || !by_key.key?(WorldSeed.natural_key(parent))
      next if retained_floor?(parent) && Location::Box.shape(attributes) == :box

      raise InvalidWorld, "#{where}: location #{attributes.fetch("name").inspect} has `parent: #{parent.inspect}`, which " \
                          "is a floor; the engine lays a floor's rooms out, and a file draws none of them"
    end
  end

  # A TOWN THE ENGINE COULD NOT LAY OUT AS THE FILE SAYS. `town:` names the
  # two parameters the engine's `town.rs` reads (`Town`): `streets`, a whole
  # number from 0 to `Town::MOST_STREETS` (the engine reads a larger one as
  # that many, which a file is told rather than left to find out), and
  # `square`, true or false. A key it does not read is refused rather than
  # dropped.
  #
  # AND A TOWN STANDS AT THE TOP OF ITS OWN PLANE: never a floor too, never
  # inside anything (`parent`), and never placed (`x`, `y`, `z`), since its
  # streets are laid out in its own plane. Its footprint is optional: the
  # engine keeps one that holds the grid and sizes one from the street count
  # otherwise. A location the file puts inside a town is one of its buildings
  # (a footprint, which the engine stands on a street) or one of its streets
  # (a box, as an exported laid-out town carries); anything else the engine
  # would never stand anywhere, and is refused.
  #
  # A DESIGNED PLAN (`plan:`) is the town's strips and plots, in its own
  # plane (`Town::Plan`, `#validate_plan!`). With one, `streets` and
  # `square` may be left out, and are the plan's; given, they must agree. A
  # strip may carry a `name`, and is then one room under it; a name that is a
  # room of this file standing on its own is that room (`TownStrip#name`,
  # `#validate_strip_name!`). It may carry a `street`, the street it is a
  # stretch of, which the lots along it are named on (`TownStrip#street`,
  # `#validate_strip_street!`).
  TOWN_KEYS = %w[streets square plan].freeze

  def validate_towns!
    towns = location_documents.select { |attributes| attributes.key?("town") }

    towns.each do |attributes|
      town = attributes["town"]
      name = attributes.fetch("name").inspect
      raise InvalidWorld, "#{where}: location #{name}'s `town:` must be a map of #{TOWN_KEYS.join(", ")}, got #{town.inspect}" unless town.is_a?(Hash)

      unknown = town.keys - TOWN_KEYS
      raise InvalidWorld, "#{where}: location #{name}'s `town:` has #{unknown.join(", ")}; there is: #{TOWN_KEYS.join(", ")}" if unknown.any?

      validate_plan!(attributes) if town.key?("plan")
      streets = town_streets(town)
      unless streets.is_a?(Integer) && streets.between?(0, Town::MOST_STREETS)
        raise InvalidWorld, "#{where}: location #{name} has `town: streets: #{streets.inspect}`; a town is a whole number " \
                            "of streets from 0 to #{Town::MOST_STREETS}"
      end
      unless [ nil, true, false ].include?(town["square"])
        raise InvalidWorld, "#{where}: location #{name} has `town: square: #{town["square"].inspect}`; it is true or false"
      end
      if town.key?("plan")
        plan = plan_of(attributes)
        if town["streets"] && town["streets"] != plan.streets
          raise InvalidWorld, "#{where}: location #{name} has `town: streets: #{town["streets"]}` and a plan of " \
                              "#{plan.streets} street(s); a planned town's count is its plan's, so leave it out or match it"
        end
        if town.key?("square") && (town["square"] == true) != plan.square?
          raise InvalidWorld, "#{where}: location #{name} has `town: square: #{town["square"]}` and a plan whose first " \
                              "strip #{plan.square? ? "is" : "is not"} a square; leave it out or match it"
        end
      end

      raise InvalidWorld, "#{where}: location #{name} is a town and a floor; a place is laid out as one or the other" if attributes.key?("floor")
      if attributes["parent"].present?
        raise InvalidWorld, "#{where}: location #{name} is a town and has `parent: #{attributes["parent"].inspect}`; a town " \
                            "stands at the top of its own plane, where its streets are laid out"
      end

      placed = (Location::Box::POSITION & attributes.keys).reject { |column| attributes[column].nil? }
      if placed.any?
        raise InvalidWorld, "#{where}: location #{name} is a town and carries #{placed.join(", ")}; a town is a place, with " \
                            "a footprint at most, and its streets are laid out in its own plane"
      end
    end

    by_key = towns.index_by { |attributes| WorldSeed.natural_key(attributes.fetch("name")) }
    location_documents.each do |attributes|
      parent = attributes["parent"]
      next if parent.blank? || !by_key.key?(WorldSeed.natural_key(parent))
      next if Location::Box.shape(attributes).in?(%i[footprint box])

      raise InvalidWorld, "#{where}: location #{attributes.fetch("name").inspect} has `parent: #{parent.inspect}`, which " \
                          "is a town, and no footprint; a location in a town is a building of it (width and depth), " \
                          "which the engine stands on a street, or one of its streets (a box)"
    end
  end

  # A TOWN'S STREET COUNT: the file's, or a planned town's plan's.
  def town_streets(town)
    return town["streets"] if town.key?("streets") || !town.key?("plan")

    Array(town.dig("plan", "strips")).count { |strip| strip.is_a?(Hash) && strip["kind"] != Town::SQUARE }
  end

  # WHETHER A TOWN HAS A SQUARE: the file's, or a planned town's plan's.
  def town_square(town)
    return town["square"] == true if town.key?("square") || !town.key?("plan")

    Array(town.dig("plan", "strips")).first.then { |strip| strip.is_a?(Hash) && strip["kind"] == Town::SQUARE }
  end

  PLAN_KEYS = %w[strips plots].freeze
  STRIP_KEYS = %w[kind x y width depth name street].freeze
  PLOT_KEYS = %w[strip side x y width depth door building kind].freeze

  # A TOWN'S PLAN BLOCK THE ENGINE COULD NOT LAY OUT AS THE FILE SAYS: the
  # shape of every strip and plot, each plot's building a building of this
  # town the file declares, and then every check `Town::Plan` holds a stored
  # plan to -- the same rule, asked before a row exists.
  def validate_plan!(attributes)
    name = attributes.fetch("name").inspect
    plan = attributes.dig("town", "plan")
    unless plan.is_a?(Hash) && (plan.keys - PLAN_KEYS).empty? && plan["strips"].is_a?(Array) && plan["strips"].any?
      raise InvalidWorld, "#{where}: location #{name}'s `town: plan:` must be a map of #{PLAN_KEYS.join(" and ")}, " \
                          "with at least one strip, got #{plan.inspect}"
    end
    unless plan["plots"].nil? || plan["plots"].is_a?(Array)
      raise InvalidWorld, "#{where}: location #{name}'s `town: plan: plots:` must be a list, got #{plan["plots"].inspect}"
    end

    plan["strips"].each_with_index { |strip, index| validate_strip!(name, strip, index) }
    plan["strips"].each_with_index { |strip, index| validate_strip_name!(attributes, strip, index) }
    plan["strips"].each_with_index { |strip, index| validate_strip_street!(attributes, strip, index) }
    Array(plan["plots"]).each_with_index { |plot, index| validate_plot!(attributes, plot, index) }
    problem = plan_of(attributes).problems.first
    raise InvalidWorld, "#{where}: #{problem.message}" if problem
  end

  def validate_strip!(name, strip, index)
    where_strip = "location #{name}'s `town: plan:` strip #{index}"
    raise InvalidWorld, "#{where}: #{where_strip} must be a map of #{STRIP_KEYS.join(", ")}" unless strip.is_a?(Hash)

    unknown = strip.keys - STRIP_KEYS
    raise InvalidWorld, "#{where}: #{where_strip} has #{unknown.join(", ")}; there is: #{STRIP_KEYS.join(", ")}" if unknown.any?
    unless Location::Kind::KINDS.include?(strip["kind"])
      raise InvalidWorld, "#{where}: #{where_strip} has `kind: #{strip["kind"].inspect}`; a strip is a kind of " \
                          "location/kind.yml (#{Town::STREET}, #{Town::SQUARE}, ...)"
    end
    validate_rectangle!(where_strip, strip)
  end

  # A STRIP'S NAME, when it has one: words a room may be called
  # (`Location::RoomName::LIMIT`), and either a name no location of this file
  # has -- the engine makes a street under it -- or the name of a room this
  # file declares that the engine can move into the town: one standing on its
  # own, or already the town's, and neither a building, a town nor a floor
  # (the engine's `turn::town::adoptable`). A name is one room, so two strips
  # never share one (`Town::Plan`).
  def validate_strip_name!(attributes, strip, index)
    return unless strip.key?("name")

    town = attributes.fetch("name")
    where_strip = "location #{town.inspect}'s `town: plan:` strip #{index}"
    name = strip["name"]
    unless name.is_a?(String) && name.strip.present? && name.length < Location::RoomName::LIMIT
      raise InvalidWorld, "#{where}: #{where_strip} has `name: #{name.inspect}`; a strip's name is the words its room " \
                          "is called, shorter than #{Location::RoomName::LIMIT} characters"
    end

    key = WorldSeed.natural_key(name)
    document = location_documents.find { |candidate| WorldSeed.natural_key(candidate.fetch("name")) == key }
    return if document.nil?

    parent = document["parent"].presence
    held = !document.key?("town") && !document.key?("floor") && Location::Box.shape(document) != :footprint &&
           (parent.nil? || WorldSeed.natural_key(parent) == WorldSeed.natural_key(town))
    return if held

    raise InvalidWorld, "#{where}: #{where_strip} is named #{name.inspect}, which is a location of this file the " \
                        "engine cannot lay the strip out as; a strip named for a location is that room, so it must " \
                        "be a room standing on its own or already #{town}'s, not a building, a town or a floor"
  end

  # A STRIP'S STREET, when it has one: the words every lot along it is named
  # on ("the third house on Low Row", the engine's `town::street_lot_names`),
  # so words a lot's name can end in -- short enough, no comma, and not the
  # town's own name, each of which the engine would refuse in a lot's name
  # (`Location::RoomName`) and quietly name the lot by the town's count
  # instead. Several strips share one street.
  def validate_strip_street!(attributes, strip, index)
    return unless strip.key?("street")

    town = attributes.fetch("name")
    where_strip = "location #{town.inspect}'s `town: plan:` strip #{index}"
    street = strip["street"]
    town_key = WorldSeed.natural_key(town)
    named = street.is_a?(String) && street.strip.present?
    fits = named && street.length < Location::RoomName::LIMIT - "the ninety-ninth workshop on ".length
    if !fits || street.include?(",") ||
       WorldSeed.natural_key(street).match?(/(?<![[:alnum:]])#{Regexp.escape(town_key)}(?![[:alnum:]])/)
      raise InvalidWorld, "#{where}: #{where_strip} has `street: #{street.inspect}`; a street is the words its lots " \
                          "are named on (\"the first house on Low Row\"), so it has no comma, does not hold " \
                          "#{town.inspect}, and leaves a lot's name shorter than #{Location::RoomName::LIMIT} characters"
    end
  end

  def validate_plot!(attributes, plot, index)
    name = attributes.fetch("name").inspect
    where_plot = "location #{name}'s `town: plan:` plot #{index}"
    raise InvalidWorld, "#{where}: #{where_plot} must be a map of #{PLOT_KEYS.join(", ")}" unless plot.is_a?(Hash)

    unknown = plot.keys - PLOT_KEYS
    raise InvalidWorld, "#{where}: #{where_plot} has #{unknown.join(", ")}; there is: #{PLOT_KEYS.join(", ")}" if unknown.any?
    unless plot["strip"].is_a?(Integer)
      raise InvalidWorld, "#{where}: #{where_plot} has `strip: #{plot["strip"].inspect}`; it is the index of a strip of the plan"
    end
    unless Location::Box::WALLS.include?(plot["side"])
      raise InvalidWorld, "#{where}: #{where_plot} has `side: #{plot["side"].inspect}`; it is one of " \
                          "#{Location::Box::WALLS.join(", ")}, the side of its strip it stands on"
    end
    validate_rectangle!(where_plot, plot)
    door = plot["door"]
    unless door.is_a?(Array) && door.size == 2 && door.all?(Integer)
      raise InvalidWorld, "#{where}: #{where_plot} has `door: #{door.inspect}`; it is [x, y], the cell its door opens from"
    end
    unless plot["kind"].nil? || Location::Kind::BUILDINGS.include?(plot["kind"])
      raise InvalidWorld, "#{where}: #{where_plot} has `kind: #{plot["kind"].inspect}`; a plot's kind is a building " \
                          "of location/kind.yml (#{Location::Kind::BUILDINGS.first(3).join(", ")}, ...)"
    end
    building = plot["building"]
    return if building.nil? || plan_building?(attributes, building)

    raise InvalidWorld, "#{where}: #{where_plot} has `building: #{building.inspect}`, which is not a building of " \
                        "#{name} this file declares (a footprint whose `parent` is the town, or that a connection joins to it)"
  end

  def validate_rectangle!(label, rectangle)
    whole = rectangle.values_at("x", "y").all?(Integer) && rectangle.values_at("width", "depth").all? { |side| side.is_a?(Integer) && side.positive? }
    return if whole

    raise InvalidWorld, "#{where}: #{label} needs whole-pace x and y and a positive width and depth, got " \
                        "#{rectangle.slice("x", "y", "width", "depth").inspect}"
  end

  # WHETHER `building` NAMES A BUILDING OF THE TOWN `attributes`: a location
  # of this file with a footprint that is the town's (`parent`) or that a
  # connection joins to it -- the buildings the engine stands on its streets.
  # Once the town is laid out that connection is the building's doorway onto
  # its street, a room of the town, so the export of a laid-out town joins the
  # building to the street and not the town; that is still the town's
  # building, or a planned town that took one by a connection could never be
  # loaded back from its own export.
  def plan_building?(attributes, building)
    town = WorldSeed.natural_key(attributes.fetch("name"))
    key = WorldSeed.natural_key(building)
    document = location_documents.find { |candidate| WorldSeed.natural_key(candidate.fetch("name")) == key }
    return false if document.nil? || Location::Box.shape(document) != :footprint
    return true if document["parent"].present? && WorldSeed.natural_key(document["parent"]) == town

    of_the_town = location_documents.filter_map do |candidate|
      WorldSeed.natural_key(candidate.fetch("name")) if candidate["parent"].present? && WorldSeed.natural_key(candidate["parent"]) == town
    end << town
    connection_documents.any? do |connection|
      next false unless connection.is_a?(Hash)

      ends = Array(connection["between"]).map { |end_name| WorldSeed.natural_key(end_name.to_s) }
      ends.include?(key) && ends.intersect?(of_the_town)
    end
  end

  # A FILE'S PLAN AS UNSAVED ROWS, for `Town::Plan` to hold to the rules a
  # stored plan is held to.
  def plan_of(attributes)
    plan = attributes.dig("town", "plan")
    town = Town.new
    rectangle = ->(row) { row.slice("x", "y", "width", "depth") }
    plan["strips"].each_with_index do |strip, index|
      town.strips.build(rectangle.call(strip).merge(position: index, kind: strip["kind"], name: strip["name"],
                                                    street: strip["street"]))
    end
    Array(plan["plots"]).each_with_index do |plot, index|
      town.plots.build(rectangle.call(plot).merge(position: index, strip: plot["strip"], side: plot["side"],
                                                  door_x: plot.dig("door", 0), door_y: plot.dig("door", 1),
                                                  kind: plot["kind"]))
    end
    footprint = [ attributes["width"], attributes["depth"] ] if attributes["width"] && attributes["depth"]
    Town::Plan.new(name: attributes.fetch("name"), strips: town.strips.to_a, plots: town.plots.to_a, footprint: footprint)
  end

  # WHETHER `attributes` IS A BUILDING OF A TOWN THIS FILE DECLARES: a footprint
  # and a `parent` that is a `town:` location. It may carry a building's word,
  # as a place standing on its own may (`#validate_kinds!`): the engine stands
  # it on a street, and lays it out as that building when somebody walks in.
  def building_of_a_town?(attributes)
    parent = attributes["parent"]
    return false if parent.blank? || Location::Box.shape(attributes) != :footprint

    location_documents.any? do |candidate|
      candidate.key?("town") && WorldSeed.natural_key(candidate.fetch("name")) == WorldSeed.natural_key(parent)
    end
  end

  # A FLOOR STOCKED WITH WHAT IT HAS NO ROOM FOR, OR WITH A THING THAT IS NOT
  # ONE. The engine clamps a count to the rooms it can stock and leaves nothing
  # for a healing thing with no name; the file is told instead.
  def validate_supplies!(floor, name)
    safe = floor["safe_rooms"]
    unless safe.nil? || (safe.is_a?(Integer) && !safe.negative?)
      raise InvalidWorld, "#{where}: location #{name} has `floor: safe_rooms: #{safe.inspect}`; a floor has a whole " \
                          "number of safe rooms from 0"
    end
    if safe.to_i.positive? && safe > floor["rooms"] - 2
      raise InvalidWorld, "#{where}: location #{name} has `floor: safe_rooms: #{safe}` and `rooms: #{floor["rooms"]}`; " \
                          "a safe room is never the entry nor the way down, so a floor has at most rooms - 2"
    end

    healing = floor["healing"]
    return if healing.nil?
    unless healing.is_a?(Hash)
      raise InvalidWorld, "#{where}: location #{name}'s `floor: healing:` must be a map of #{HEALING_KEYS.join(", ")}, " \
                          "got #{healing.inspect}"
    end

    unknown = healing.keys - HEALING_KEYS
    raise InvalidWorld, "#{where}: location #{name}'s `floor: healing:` has #{unknown.join(", ")}; there is: #{HEALING_KEYS.join(", ")}" if unknown.any?

    count = healing["count"]
    unless count.nil? || (count.is_a?(Integer) && !count.negative?)
      raise InvalidWorld, "#{where}: location #{name} has `floor: healing: count: #{count.inspect}`; a floor leaves a " \
                          "whole number of healing things from 0"
    end
    return unless count.to_i.positive?

    blank = %w[name description].select { |key| healing[key].to_s.strip.empty? }
    return if blank.none?

    raise InvalidWorld, "#{where}: location #{name} leaves #{count} healing thing(s) with no #{blank.join(" or ")}; " \
                        "`floor: healing:` names the thing and says what it is"
  end

  # A GUARD THE ENGINE COULD NOT STAND WHERE THE FILE POSTS THEM. The engine
  # stands a posted guard in the floor's way-down room only while they stand
  # nowhere, so the file keeps them `absent: true` and places them nowhere;
  # they stand there with a whole body, since a guard is there to be fought;
  # they are somebody the party is not (no protagonist, no companion); and they
  # keep one floor, since `characters.posted_to_id` holds one.
  def validate_guards!(floors)
    posted = {}

    floors.each do |attributes|
      name = attributes.fetch("name").inspect
      guards = attributes.dig("floor", "guards")
      next if guards.nil?

      unless guards.is_a?(Array) && guards.all? { |guard| guard.is_a?(String) && guard.present? }
        raise InvalidWorld, "#{where}: location #{name} has `floor: guards: #{guards.inspect}`; it is a list of the " \
                            "names of characters of this file"
      end

      guards.each do |guard|
        character = character_documents.find { |document| SameName.same?(document.fetch("fullname"), guard) }
        raise InvalidWorld, "#{where}: floor #{name} posts #{guard.inspect}, which is not a character of this file" if character.nil?

        who = character.fetch("fullname").inspect
        if character["is_protagonist"] == true || character["is_companion"] == true
          raise InvalidWorld, "#{where}: floor #{name} posts #{who}, who is the protagonist or a companion; a guard is " \
                              "somebody the party meets"
        end
        unless retained_floor?(attributes.fetch("name")) || (character["absent"] == true && character["location"].blank?)
          raise InvalidWorld, "#{where}: floor #{name} posts #{who}, who is not `absent: true` with no `location`; the " \
                              "engine stands a guard on the floor when it lays it out, so the file keeps them nowhere"
        end
        unless character["stats"].is_a?(Hash)
          raise InvalidWorld, "#{where}: floor #{name} posts #{who}, who has no `stats`; a guard stands with a whole " \
                              "body, #{STAT_KEYS.map { |key| "`#{key}`" }.join(", ")}"
        end
        if (other = posted[character.fetch("fullname")])
          raise InvalidWorld, "#{where}: #{who} is posted to two floors, #{other} and #{name}; a guard keeps one"
        end

        posted[character.fetch("fullname")] = name
      end
    end
  end

  def validate_way_down!(attributes, floors)
    name = attributes.fetch("name")
    down = attributes.dig("floor", "down")
    return if down.nil?

    key = WorldSeed.natural_key(down.to_s)
    raise InvalidWorld, "#{where}: floor #{name.inspect} goes down to itself" if key == WorldSeed.natural_key(name)
    unless floors.key?(key)
      raise InvalidWorld, "#{where}: floor #{name.inspect} goes down to #{down.inspect}, which is not a `floor:` location " \
                          "of this file"
    end

    joined = connection_documents.any? do |connection|
      Array(connection["between"]).map { |end_name| WorldSeed.natural_key(end_name.to_s) }.sort ==
        [ WorldSeed.natural_key(name), key ].sort
    end
    unless joined
      raise InvalidWorld, "#{where}: floor #{name.inspect} goes down to #{down.inspect}, and no connection joins the two; " \
                          "the way down is a doorway between them"
    end

    seen = [ WorldSeed.natural_key(name) ]
    walker = key
    while walker
      if seen.include?(walker)
        ring = (seen + [ walker ]).map { |floor| floors.fetch(floor).fetch("name") }
        raise InvalidWorld, "#{where}: these floors go down into each other: #{ring.join(" -> ")}"
      end

      seen << walker
      walker = floors[walker]&.dig("floor", "down")&.then { |next_down| WorldSeed.natural_key(next_down.to_s) }
    end
  end

  def validate_populations!
    location_documents.each do |attributes|
      unless [ nil, true, false ].include?(attributes["sanctuary"])
        raise InvalidWorld, "#{where}: location #{attributes.fetch("name").inspect} has " \
                            "`sanctuary: #{attributes["sanctuary"].inspect}`; it is true or false"
      end

      population = attributes["population"]
      next if population.blank? || Location::Population::BANDS.key?(population)

      raise InvalidWorld, "#{where}: location #{attributes.fetch("name").inspect} has " \
                          "`population: #{population.inspect}`; " \
                          "there is: #{Location::Population::LABELS.join(", ")}"
    end
  end

  # A SORT OF PLACE OR A DENSITY THE ENGINE HAS NO WORD FOR. `Location::Kind`'s
  # lists are closed, so a word outside them is a typo and is named here with
  # the file and the room, `#validate_populations!`'s rule and its reason; a
  # blank key means the file does not say, and passes.
  #
  # A FLOOR'S `kind:` IS A BUILDING'S (`Location::Kind::BUILDINGS`): nobody
  # stands in a floor, and its word deals its rooms their sorts as the engine
  # lays them out (`Floor`). A PLACE -- a footprint (`width`, `depth`) and no
  # `parent` -- may carry either sort of word: a building's lays its inside out
  # as that building whatever the place call names (`Location::Generator`), and
  # any other is the room's own sort as before. So may A BUILDING OF A TOWN --
  # a footprint whose `parent` is a town (`#building_of_a_town?`) -- which the
  # engine stands on a street and lays out as that building. Any other room
  # with a parent, or a location with no footprint, carries only a room's word.
  def validate_kinds!
    location_documents.each do |attributes|
      kinds = if attributes.key?("floor")
        Location::Kind::BUILDINGS
      elsif (attributes["width"] && attributes["depth"] && attributes["parent"].blank?) || building_of_a_town?(attributes)
        Location::Kind::KINDS + Location::Kind::BUILDINGS
      else
        Location::Kind::KINDS
      end
      { "kind" => kinds, "density" => Location::Kind::DENSITIES }.each do |key, words|
        word = attributes[key]
        next if word.blank? || words.include?(word)

        raise InvalidWorld, "#{where}: location #{attributes.fetch("name").inspect} has " \
                            "`#{key}: #{word.inspect}`; there is: #{words.join(", ")}"
      end
    end
  end

  # A HAZARD THE ENGINE HAS NO TABLE FOR, OR HALF OF ONE, on either a room or a
  # doorway. `Location::HAZARDS` and `LocationConnection::HAZARDS` are the two
  # closed catalogues -- the labels are what an author reads and the numbers are
  # what the engine rolls -- so a word outside them is a typo, and it is named
  # here with the file and the room rather than surfacing as a validation error
  # on a column. Same reason the dangers and the inscriptions are checked here.
  #
  # HALF A HAZARD IS THE OTHER MISTAKE and it is the silent one: a `hazard:`
  # with no `hazard_die:` reads as though the file said something and the room
  # is simply not hazardous. `Location` and `LocationConnection` both refuse the
  # pair too, so a file with the fault never loads either way; this names it.
  #
  # AND `hazard_from:` MUST NAME ONE OF THE EDGE'S OWN TWO ENDS. It is the whole
  # of how a file says which direction costs something, so a name outside the
  # pair -- a typo, or the room next door -- would load an edge with no hazard
  # on it at all and no complaint.
  def validate_hazards!
    location_documents.each do |attributes|
      validate_one_hazard!(Location::HAZARDS, attributes, "location #{attributes.fetch("name").inspect}")
    end

    connection_documents.each do |attributes|
      pair = Array(attributes["between"])
      where_it_is = "connection #{pair.join(" <-> ")}"
      validate_one_hazard!(LocationConnection::HAZARDS, attributes, where_it_is)

      from = attributes["hazard_from"]
      if attributes["hazard"].present? && from.blank?
        raise InvalidWorld, "#{where}: #{where_it_is} has a `hazard` and no `hazard_from` -- a doorway's hazard is " \
                            "one-way, so the file has to say which of the two rooms you are leaving when it is paid"
      end
      next if from.blank? || pair.any? { |name| WorldSeed.natural_key(name) == WorldSeed.natural_key(from) }

      raise InvalidWorld, "#{where}: #{where_it_is} has `hazard_from: #{from.inspect}`, which is not one of its own " \
                          "two ends (#{pair.join(", ")})"
    end
  end

  # A LAYOUT A FILE CAN GET WRONG, and a file is held to every rule the records
  # allow -- `#validate_stats!`'s argument for a body, said for a place. A
  # hand-authored world IS the decision about what is inside what; a half-laid
  # out one is an editing slip, and the slip is silent. A position on a room
  # with no `parent` reads against nothing at all, and two rooms in the same
  # place at once load without complaint and are only ever noticed by somebody
  # drawing the map.
  #
  # `Location::Box` owns what a whole shape IS -- an extent alone is a
  # FOOTPRINT, the plane a place's children are read in; all five is a BOX, a
  # room placed on a storey of its parent; anything else is partial. What is
  # here is the six rules a FILE is held to on top of that:
  #
  #   whole      one of `Location::Box.shape`'s three whole answers. `Location`
  #              refuses a partial one too, so a file with one never loads
  #              either way; this names the file and the room.
  #   integers   whole numbers, with a positive width and depth. A room zero
  #              paces across is a room nothing can stand in.
  #   framed     a BOX needs a `parent`, because coordinates are local to a
  #              parent and there is no global space -- or, inside nothing,
  #              sits at the origin of its own plane (`0, 0` on storey `0`),
  #              which is how a room that stands on its own is laid out. A
  #              footprint needs neither, and must not be made to: something
  #              has to sit at the top of the containment tree.
  #   footprint  and that parent needs an extent of its own, or the plane the
  #              child's position is read in does not exist.
  #   declared   `parent` names one of this file's own locations, and not
  #              itself, and not a cycle -- a room cannot be inside a place that
  #              is inside it.
  #   apart      no two boxes under one parent on one storey overlap. Across
  #              storeys is not an overlap at all: 2.5D, so each floor is its
  #              own plane (the captain's third ruling of 2026-09-06).
  #
  # `rake game:doctor` reports these faults on a database that already carries
  # them -- all but the half of `declared` that is a question about a file and
  # not about a row, that a `parent` names a location THIS FILE declares -- which
  # is what makes a world written before any of this diagnosable rather than
  # unloadable. The file is held to the stronger rule.
  def validate_boxes!
    location_documents.each do |attributes|
      validate_one_box!(attributes)
      validate_one_parent!(attributes)
    end

    validate_floor_shapes!
    validate_retained_supplies!
    validate_no_parent_cycles!
    validate_boxes_do_not_overlap!
  end

  # A shaped floor is durable geometry, not a recipe to roll again under new
  # IDs. Its export includes all siblings and their contents. Legacy floor
  # recipes, with no recorded outlines, retain their existing load behavior.
  def retained_floor?(name)
    location_documents.any? do |room|
      !room["floor_shape"].nil? && room["parent"].present? && SameName.same?(room["parent"], name)
    end
  end

  def validate_floor_shapes!
    profile = story_document["layout_profile"]
    unless profile.nil? || Story::LAYOUT_PROFILES.include?(profile)
      raise InvalidWorld, "#{where}: unknown layout_profile #{profile.inspect}"
    end
    location_documents.each do |attributes|
      Location::FloorShape.of(attributes) unless attributes["floor_shape"].nil?
    rescue Location::FloorShape::Invalid => e
      raise InvalidWorld, "#{where}: #{attributes.fetch("name")}: invalid floor_shape: #{e.message}"
    end
  end

  def validate_retained_supplies!
    owners = location_documents.map { |room| [ room, Array(room["items"]) ] } +
             character_documents.map { |person| [ nil, Array(person["items"]) ] }
    owners.each do |room, items|
      items.each do |item|
        next if item["supply"].nil?
        parent = room && location_documents.find { |place| SameName.same?(place["name"], room["parent"]) }
        next if item["supply"] == "floor" && parent&.key?("floor") && retained_floor?(parent.fetch("name"))

        raise InvalidWorld, "#{where}: #{item.fetch("name")}: supply is only retained for a recorded shaped floor"
      end
    end
  end

  def validate_one_box!(attributes)
    room = attributes.fetch("name").inspect
    written = Location::Box::COLUMNS.reject { |column| attributes[column].nil? }
    return if written.empty?

    if Location::Box.partial?(attributes)
      raise InvalidWorld, "#{where}: location #{room} carries #{written.join(", ")}, which is neither a " \
                          "footprint (#{Location::Box::EXTENT.join(", ")}) nor a box (all of " \
                          "#{Location::Box::COLUMNS.join(", ")}) -- a place missing part of either has no shape " \
                          "the engine can read"
    end

    written.each do |column|
      value = attributes[column]
      raise InvalidWorld, "#{where}: location #{room} has `#{column}: #{value.inspect}`; a box is whole " \
                          "numbers of paces" unless value.is_a?(Integer)
    end

    Location::Box::EXTENT.each do |column|
      next if attributes[column].positive?

      raise InvalidWorld, "#{where}: location #{room} has `#{column}: #{attributes[column]}` -- a place is at " \
                          "least one pace across, and one that is not is a place nothing can stand in"
    end
  end

  # WHAT A `parent` HAS TO NAME, and the rules a BOX brings with it. Checked here
  # rather than in `#load_containment!` because that runs inside the transaction
  # and reports by column; somebody editing YAML needs the file and the room.
  def validate_one_parent!(attributes)
    room = attributes.fetch("name")
    parent = attributes["parent"]
    placed = Location::Box.shape(attributes) == :box

    if parent.blank?
      return unless placed
      return if Location::Box::POSITION.all? { |column| attributes[column].zero? }

      raise InvalidWorld, "#{where}: location #{room.inspect} has a position off the origin and is inside " \
                          "nothing -- #{Location::Box::POSITION.join(", ")} are read in the parent's own plane, so " \
                          "a room placed anywhere else needs a `parent`. A room that stands on its own sits at " \
                          "0, 0 on storey 0 of its own plane; a place at the top of an interior carries " \
                          "#{Location::Box::EXTENT.join(" and ")} alone."
    end

    found = location_documents.detect { |candidate| WorldSeed.natural_key(candidate.fetch("name")) == WorldSeed.natural_key(parent) }
    if found.nil?
      raise InvalidWorld, "#{where}: location #{room.inspect} has `parent: #{parent.inspect}`, which this file " \
                          "does not declare as a location"
    end

    if WorldSeed.natural_key(found.fetch("name")) == WorldSeed.natural_key(room)
      raise InvalidWorld, "#{where}: location #{room.inspect} is its own `parent`"
    end

    return unless placed
    return if Location::Box::EXTENT.none? { |column| found[column].nil? }

    raise InvalidWorld, "#{where}: location #{room.inspect} is placed inside #{found.fetch("name").inspect}, " \
                        "which has no footprint of its own -- so the plane its position is read in does not exist"
  end

  # A ROOM INSIDE A PLACE THAT IS INSIDE IT. Refused rather than loaded, because
  # a cycle is a containment graph with no outermost place: nothing that walks
  # it upwards -- a description, a map, a repair -- has a stopping condition.
  def validate_no_parent_cycles!
    parents = location_documents.to_h do |attributes|
      [ WorldSeed.natural_key(attributes.fetch("name")),
        attributes["parent"].presence&.then { |name| WorldSeed.natural_key(name) } ]
    end

    parents.each_key do |start|
      seen = [ start ]
      walker = parents[start]
      while walker
        if seen.include?(walker)
          raise InvalidWorld, "#{where}: these locations contain each other: #{(seen + [ walker ]).join(" -> ")}"
        end

        seen << walker
        walker = parents[walker]
      end
    end
  end

  # TWO ROOMS IN THE SAME PLACE AT ONCE, decided exactly the way
  # `Story::Doctor#overlapping_sibling_rooms` decides it, off the same
  # `Location::Box` -- so the file and the database cannot disagree about what
  # an overlap is.
  def validate_boxes_do_not_overlap!
    # A room inside nothing is its own plane, so it has no siblings.
    placed = location_documents.select { |attributes| Location::Box.of(attributes) && attributes["parent"].present? }

    placed.group_by { |attributes| [ WorldSeed.natural_key(attributes.fetch("parent")), attributes.fetch("z") ] }
          .each_value do |siblings|
      siblings.combination(2).each do |one, other|
        next unless Location::FloorShape.overlap?(Location::FloorShape.of(one), Location::FloorShape.of(other))

        raise InvalidWorld, "#{where}: #{one.fetch("name").inspect} (#{Location::Box.of(one)}) and " \
                            "#{other.fetch("name").inspect} (#{Location::Box.of(other)}) are both inside " \
                            "#{one.fetch("parent").inspect} and are in the same place at once"
      end
    end
  end

  # WHERE IN A ROOM A FILE MAY PUT A THING OR A PERSON, and it is OPT-IN like
  # every box key: a file that writes neither `x` nor `y` on an item or a
  # character is saying "unplaced", which is what every row of all three
  # checked-in worlds is and what the two nullable columns mean
  # (`Location::Spot`).
  #
  # `#validate_boxes!`' ARGUMENT, SAID FOR A THING RATHER THAN A ROOM: a
  # hand-authored world IS the decision about what is where, and every one of
  # these mistakes is silent. A position on an item in somebody's hands reads
  # against nothing; a position in a room with no box reads against a plane that
  # does not exist; a position through the wall loads without complaint and is
  # only ever noticed by somebody drawing the floor plan.
  #
  # THE FOUR RULES A FILE IS HELD TO, on top of what `Location::Spot` says a
  # position IS:
  #
  #   whole      both numbers or neither -- `Location::Spot.shape`'s two whole
  #              answers. `Item` and `Character` refuse a partial one too, so a
  #              file with one never loads either way; this names the file and
  #              the row.
  #   integers   whole numbers of paces, like a box's five.
  #   on a floor a position needs a room to be read in. An item nested under a
  #              `characters[]` entry is in a pair of hands and has none; a
  #              character with no `location` is nowhere and has none.
  #   inside     that room carries a BOX -- all five columns, so it has a plane
  #              -- and the two numbers are on its floor
  #              (`Location::Box#contains?`, half-open like everything else).
  #
  # `rake game:doctor` reports all four on a database that already carries them,
  # so a world written before any of this is diagnosable rather than unloadable.
  # The file is held to the stronger rule.
  def validate_positions!
    boxes = location_documents.to_h { |attributes| [ WorldSeed.natural_key(attributes.fetch("name")), attributes ] }

    location_documents.each do |attributes|
      room = attributes.fetch("name")
      Array(attributes["items"]).each { |item| validate_one_position!(item, "item", "name", room, boxes) }
    end

    character_documents.each do |attributes|
      person = attributes.fetch("fullname")
      Array(attributes["items"]).each do |item|
        next if Location::Spot.shape(item) == :none

        raise InvalidWorld, "#{where}: item #{item.fetch("name").inspect} is in #{person.inspect}'s hands and " \
                            "carries #{Location::Spot::COLUMNS.join(", ")} -- a position is read in the plane of " \
                            "the room a thing is LYING in, and something being carried is in no room"
      end

      validate_one_position!(attributes, "character", "fullname", attributes["location"], boxes)
    end
  end

  # ONE ROW'S TWO NUMBERS, against the room the file puts it in. `room` is a
  # name and may be nil -- a character with no `location` is nowhere -- which is
  # the "on a floor" rule for a person.
  def validate_one_position!(attributes, kind, name_key, room, boxes)
    return if Location::Spot.shape(attributes) == :none

    subject = "#{kind} #{attributes.fetch(name_key).inspect}"

    if Location::Spot.partial?(attributes)
      written = Location::Spot::COLUMNS.select { |column| attributes[column] }
      raise InvalidWorld, "#{where}: #{subject} carries #{written.join(", ")} and not the other of " \
                          "#{Location::Spot::COLUMNS.join(", ")} -- a position is both numbers or neither"
    end

    Location::Spot::COLUMNS.each do |column|
      next if attributes[column].is_a?(Integer)

      raise InvalidWorld, "#{where}: #{subject} has `#{column}: #{attributes[column].inspect}`; a position is " \
                          "whole numbers of paces"
    end

    if room.blank?
      raise InvalidWorld, "#{where}: #{subject} carries #{Location::Spot::COLUMNS.join(", ")} and is in no room -- " \
                          "a position is read in the plane of the room a row is in, and nowhere is not one"
    end

    found = boxes[WorldSeed.natural_key(room)]
    box = found && Location::FloorShape.of(found)
    if box.nil?
      raise InvalidWorld, "#{where}: #{subject} is #{Location::Spot.of(attributes)} in #{room.inspect}, which " \
                          "carries no box -- so the plane its position is read in does not exist"
    end

    return if box.contains?(Location::Spot.of(attributes))

    raise InvalidWorld, "#{where}: #{subject} is #{Location::Spot.of(attributes)} in #{room.inspect}, which is " \
                        "#{box} -- so it is outside the room it is in"
  end

  def validate_one_hazard!(catalogue, attributes, where_it_is)
    hazard = attributes["hazard"]
    die = attributes["hazard_die"]
    return if hazard.blank? && die.blank?

    unless catalogue.key?(hazard)
      raise InvalidWorld, "#{where}: #{where_it_is} has `hazard: #{hazard.inspect}`; there is: #{catalogue.keys.join(", ")}"
    end

    if catalogue.equal?(LocationConnection::HAZARDS) && hazard == LocationConnection::FALL
      return if die.blank?

      raise InvalidWorld, "#{where}: #{where_it_is} has `hazard: fall` and `hazard_die: #{die.inspect}`; a fall's dice " \
                          "are the storeys it drops and the world's gravity, so it takes no die"
    end

    return if Location::HAZARD_DICE.include?(die)

    raise InvalidWorld, "#{where}: #{where_it_is} has `hazard_die: #{die.inspect}`; a hazard is a key AND a die, " \
                        "and the dice are: #{Location::HAZARD_DICE.join(", ")}"
  end

  # WORDS ON A THING WITH NOTHING WRITTEN ON IT, caught here rather than three
  # records later. `Item` validates the same pair inside the transaction, so a
  # file with the fault never loads either way -- but the record's error names a
  # column and this one names the file and the item, which is what somebody
  # editing YAML needs. Same reason the mechanics are checked here.
  def validate_inscriptions!
    (character_documents + location_documents).each do |owner|
      Array(owner["items"]).each do |item|
        next if item["inscription"].blank? || item["readable"] == true

        raise InvalidWorld,
              "#{where}: item #{item.fetch("name").inspect} has an `inscription` and is not `readable: true` -- " \
              "an inscription is the words on a thing that has writing on it, so the two go together"
      end
    end
  end

  # A BULK THE ENGINE HAS NO TABLE FOR. `Item::BULK` is the closed set of what a
  # thing may weigh -- the labels are what an author reads and the numbers are
  # what the engine subtracts from a thrower's strength -- so a fifth word is a
  # typo. `Item` validates the same key inside the transaction, so a file with
  # the fault never loads either way; the record's error names a column and this
  # one names the FILE and the ITEM, which is what somebody editing YAML needs.
  # Same reason the inscriptions, the stats and the dangers are checked here.
  def validate_physical_parameters!
    items = (character_documents + location_documents).flat_map { |owner| Array(owner["items"]) }
    items.each do |item|
      if item["use_kind"].present? && !Item::USE_KINDS.include?(item["use_kind"])
        raise InvalidWorld, "#{where}: item #{item['name'].inspect} has an unknown use_kind"
      end
      if item.key?("combustible") && ![ true, false ].include?(item["combustible"])
        raise InvalidWorld, "#{where}: item #{item['name'].inspect} needs a boolean combustible value"
      end
      if item["disposition"].present? && item["disposition"] != "intact"
        raise InvalidWorld, "#{where}: a world template cannot be consumed or burned"
      end
    end
    validate_wear!
    connection_documents.each do |edge|
      barrier = edge["barrier"].presence || "open"
      raise InvalidWorld, "#{where}: unknown passage barrier #{barrier.inspect}" unless LocationConnection::BARRIERS.include?(barrier)

      key = edge["key_template"]
      matching = items.find { |item| WorldSeed.natural_key(item["name"]) == WorldSeed.natural_key(key) } if key.present?
      if barrier == "keyed"
        unless matching && matching["use_kind"] == "key"
          raise InvalidWorld, "#{where}: a keyed passage must name a declared item with use_kind: key"
        end
      elsif key.present?
        raise InvalidWorld, "#{where}: only a keyed passage can name a key_template"
      end
    end
  end

  # WHERE A THING IS WORN, AND WHETHER IT IS. `wear:` is one of
  # `Item::WEAR_PLACES`, the engine's places on a body, and `worn:` a boolean
  # on a thing somebody in the file is holding that names one -- a worn thing
  # is carried, so a room's floor wears nothing. The engine's doctor reports
  # each of these on a row (`Story::Doctor#worn_things`); a file is refused
  # here instead, naming the file and the item.
  def validate_wear!
    [ [ character_documents, true ], [ location_documents, false ] ].each do |owners, held|
      owners.each do |owner|
        Array(owner["items"]).each do |item|
          name = item.fetch("name").inspect
          if item["wear"].present? && !Item::WEAR_PLACES.include?(item["wear"])
            raise InvalidWorld, "#{where}: item #{name} has `wear: #{item["wear"].inspect}`; " \
                                "the places on a body are: #{Item::WEAR_PLACES.join(", ")}"
          end
          next unless item.key?("worn")
          raise InvalidWorld, "#{where}: item #{name} needs a boolean worn value" unless [ true, false ].include?(item["worn"])
          next unless item["worn"]
          raise InvalidWorld, "#{where}: item #{name} is `worn: true` and names no place on a body it is worn on" if item["wear"].blank?
          raise InvalidWorld, "#{where}: item #{name} is `worn: true` and lies in a room; a worn thing is held by somebody" unless held
        end
        worn = Array(owner["items"]).select { |item| item["worn"] == true }.group_by { |item| item["wear"] }
        worn.each do |place, items|
          next if items.one?

          raise InvalidWorld, "#{where}: #{items.map { |item| item.fetch("name").inspect }.join(" and ")} are all `worn: true` " \
                              "on the #{place}, and a body wears one thing on each place"
        end
      end
    end
  end

  # A FOOTPRINT IS TWO WHOLE PACES OR MORE, ON A THING STANDING ON A FLOOR.
  # `footprint: [width, depth]` in paces, each at least one: a thing in a
  # pair of hands or lying on or in a fixture takes no floor of its own.
  def validate_footprints!
    character_documents.each do |owner|
      Array(owner["items"]).each do |item|
        next unless item.key?("footprint")

        raise InvalidWorld, "#{where}: item #{item.fetch("name").inspect} is in #{owner.fetch("fullname").inspect}'s " \
                            "hands and carries `footprint:`; a thing in a pair of hands takes no floor"
      end
    end
    location_documents.each do |room|
      Array(room["items"]).each do |item|
        next unless item.key?("footprint")

        name = item.fetch("name").inspect
        sides = item["footprint"]
        unless sides.is_a?(Array) && sides.size == 2 && sides.all? { |side| side.is_a?(Integer) && side >= 1 }
          raise InvalidWorld, "#{where}: item #{name} has `footprint: #{sides.inspect}`; a footprint is " \
                              "`[width, depth]` in whole paces, each at least 1"
        end
        next if item["within"].blank?

        raise InvalidWorld, "#{where}: item #{name} lies `within:` a fixture and carries `footprint:`; " \
                            "a thing on or in a fixture takes no floor of its own"
      end
    end
  end

  def validate_bulks!
    (character_documents + location_documents).each do |owner|
      Array(owner["items"]).each do |item|
        bulk = item["bulk"]
        next if bulk.blank? || Item::BULK.key?(bulk)

        raise InvalidWorld, "#{where}: item #{item.fetch("name").inspect} has `bulk: #{bulk.inspect}`; " \
                            "there is: #{Item::BULK.keys.join(", ")}"
      end
    end
  end

  # A FIXTURE IS FIXED AND A THING LIES ON ONE THAT IS HERE. `holds:` is one of
  # `Item::HOLDS`, on an item lying in a room, and a fixture may carry no bulk
  # but `immovable`, no position of its own beyond the room's and no `within:`.
  # `within:` names a fixture in the same room that holds things, and a thing
  # lying on one carries no position: its place in the room is the fixture's.
  # `Item`'s own validations say the same of the rows; this says it of the file,
  # before anything is written.
  def validate_fixtures!
    character_documents.each do |owner|
      Array(owner["items"]).each do |item|
        next if item["holds"].blank? && item["within"].blank?

        raise InvalidWorld, "#{where}: item #{item.fetch("name").inspect} is in #{owner.fetch("fullname").inspect}'s " \
                            "hands and carries `holds:` or `within:`; a fixture stands in a room, and so does what lies on one"
      end
    end

    location_documents.each do |room|
      items = Array(room["items"])
      fixtures = items.select { |item| item["holds"].present? }.index_by { |item| WorldSeed.natural_key(item.fetch("name")) }
      items.each do |item|
        name = item.fetch("name").inspect
        if item["holds"].present?
          raise InvalidWorld, "#{where}: item #{name} has `holds: #{item["holds"].inspect}`; there is: #{Item::HOLDS.join(", ")}" unless Item::HOLDS.include?(item["holds"])
          if item["bulk"].present? && item["bulk"] != Item::IMMOVABLE
            raise InvalidWorld, "#{where}: item #{name} is a fixture (`holds:`) with `bulk: #{item["bulk"]}`; a fixture is #{Item::IMMOVABLE}"
          end
          raise InvalidWorld, "#{where}: item #{name} is a fixture (`holds:`) and lies `within:` another; a fixture stands on the floor" if item["within"].present?
        end
        next if item["within"].blank?

        fixture = fixtures[WorldSeed.natural_key(item["within"])]
        if fixture.nil?
          raise InvalidWorld, "#{where}: item #{name} lies `within: #{item["within"].inspect}`, which is no fixture " \
                              "(`holds:`) in #{room.fetch("name").inspect}"
        end
        if fixture["holds"] == "nothing"
          raise InvalidWorld, "#{where}: item #{name} lies within #{item["within"].inspect}, which holds nothing"
        end
        next if Location::Spot.shape(item) == :none

        raise InvalidWorld, "#{where}: item #{name} lies within #{item["within"].inspect} and carries " \
                            "#{Location::Spot::COLUMNS.join(", ")}; its place in the room is the fixture's"
      end
    end
  end

  def validate_fragilities!
    (character_documents + location_documents).each do |owner|
      Array(owner["items"]).each do |item|
        fragility = item["fragility"]
        next if fragility.blank? || Item::FRAGILITIES.include?(fragility)

        raise InvalidWorld, "#{where}: item #{item.fetch("name").inspect} has `fragility: #{fragility.inspect}`; " \
                            "there is: #{Item::FRAGILITIES.join(", ")}"
      end
    end
  end

  def validate_materials!
    (character_documents + location_documents).each do |owner|
      Array(owner["items"]).each do |item|
        material = item["material"]
        next if material.blank? || Item::MATERIALS.include?(material)

        raise InvalidWorld, "#{where}: item #{item.fetch("name").inspect} has `material: #{material.inspect}`; " \
                            "there is: #{Item::MATERIALS.join(", ")}"
      end
    end
  end

  def validate_surfaces!
    location_documents.each do |room|
      surface = room["surface"]
      next if surface.blank? || Location::SURFACES.include?(surface)

      raise InvalidWorld, "#{where}: location #{room.fetch("name").inspect} has `surface: #{surface.inspect}`; " \
                          "there is: #{Location::SURFACES.join(", ")}"
    end
  end

  def validate_gravity!
    gravity = universe_document["gravity"]
    return if gravity.blank? || Universe::GRAVITIES.include?(gravity)

    raise InvalidWorld, "#{where}: the universe has `gravity: #{gravity.inspect}`; there is: #{Universe::GRAVITIES.join(", ")}"
  end

  def validate_carrying!
    carrying = universe_document["carrying"]
    return if carrying.blank? || Universe::CARRYINGS.include?(carrying)

    raise InvalidWorld, "#{where}: the universe has `carrying: #{carrying.inspect}`; there is: #{Universe::CARRYINGS.join(", ")}"
  end

  def validate_technology_level!
    level = universe_document["technology_level"]
    return if level.blank? || Universe::TECHNOLOGY_LEVELS.include?(level)

    raise InvalidWorld, "#{where}: the universe has `technology_level: #{level.inspect}`; there is: #{Universe::TECHNOLOGY_LEVELS.join(", ")}"
  end

  # A mechanic that cannot run is the worst kind of seed-file typo: the world
  # loads, the game plays, and the thing the file says happens every night never
  # happens. So the parameters are checked against the fixed tables in code, and
  # a `shuffle_connections` is checked against the graph the file actually
  # declares -- it needs at least two edges joining a `mobile` location to one
  # that is not, because it repoints one endpoint of each and there has to be
  # something to swap.
  def validate_mechanics!
    names = mechanic_documents.map { |attributes| attributes["name"] }
    raise InvalidWorld, "#{where}: every mechanic needs a `name` -- it is the key re-seeding matches on" if names.any?(&:blank?)

    duplicates = names.group_by(&:itself).select { |_, group| group.size > 1 }.keys
    raise InvalidWorld, "#{where}: duplicate mechanic names: #{duplicates.join(", ")}" if duplicates.any?

    mechanic_documents.each do |attributes|
      name = attributes.fetch("name")
      kind = attributes["kind"]
      cadence = attributes["cadence"]

      raise InvalidWorld, "#{where}: mechanic #{name.inspect} has kind #{kind.inspect}; the catalogue is #{WorldMechanic::KINDS.keys.join(", ")}" unless WorldMechanic::KINDS.key?(kind)
      raise InvalidWorld, "#{where}: mechanic #{name.inspect} has cadence #{cadence.inspect}; the cadences are #{WorldMechanic::CADENCES.keys.join(", ")}" unless WorldMechanic::CADENCES.key?(cadence)

      next unless kind == "shuffle_connections"

      if shufflable_edge_count < 2
        raise InvalidWorld, "#{where}: mechanic #{name.inspect} shuffles connections, but the file declares " \
                            "#{shufflable_edge_count} connection(s) between a `mobile: true` location and one that is not. " \
                            "It needs at least two, or nothing can move."
      end

      # TWO EDGES ARE NOT ENOUGH IF THEY HANG OFF THE SAME MOBILE ROOM, and
      # that is the rule PR 85 wrote into db/seeds/worlds/README.md as
      # authoring guidance and left uncheckable. `ShuffleConnections` judges an
      # arrangement on the ADJACENCY it induces -- which places end up joined --
      # so swapping one lane's own two exits leaves the lane opening onto
      # exactly the two places it already did, and every such candidate is
      # refused as a no-op. A world with all its shufflable edges on one mobile
      # room therefore loads, validates, plays, and never moves: the worst kind
      # of seed-file typo, and the same one the arity rule above exists to
      # catch, counted on the right thing.
      next if shufflable_mobile_rooms.size >= 2

      raise InvalidWorld, "#{where}: mechanic #{name.inspect} shuffles connections, and every one of its " \
                          "#{shufflable_edge_count} shufflable connections hangs off the same `mobile: true` location " \
                          "(#{shufflable_mobile_rooms.to_a.join(", ")}). Permuting one room's own exits among themselves " \
                          "leaves it opening onto the same places, which the mechanic refuses as a no-op, so nothing " \
                          "can ever move. Spread them over at least two mobile locations."
    end
  end

  # The `mobile: true` locations the file's shufflable edges hang off, by name.
  # Counted from the FILE, like the edges themselves.
  def shufflable_mobile_rooms
    @shufflable_mobile_rooms ||= begin
      mobile = mobile_names

      connection_documents.filter_map do |attributes|
        pair = Array(attributes["between"]).select { |name| mobile.include?(name) }
        pair.first if pair.one?
      end.to_set
    end
  end

  def mobile_names
    @mobile_names ||= location_documents.select { |attributes| attributes["mobile"] }.map { |attributes| attributes.fetch("name") }.to_set
  end

  # Counted from the FILE rather than from the database, so a hand edit is
  # caught before it loads. Edges with two mobile ends are not shufflable and
  # that is deliberate: a building whose rooms are all mobile travels as one
  # piece with its own doors intact.
  def shufflable_edge_count
    @shufflable_edge_count ||= begin
      mobile = mobile_names

      connection_documents.count do |attributes|
        pair = Array(attributes["between"])
        pair.count { |name| mobile.include?(name) } == 1
      end
    end
  end

  # A format 2 world carries its own opening arrival, and it is required rather
  # than optional on purpose: without one the first thing a player reads is the
  # opening room's own description standing in for an arrival nobody narrated,
  # and no scene records anybody in the room, so there is nobody in a freshly
  # seeded world to talk to. Both are the defects this key exists to close, and
  # a key that is usually there closes neither.
  def validate_opening_scene!(location_names, opening_location_name)
    scene = document["opening_scene"]
    raise InvalidWorld, "#{where}: a world needs an `opening_scene` -- the narrated moment the story starts in" if scene.blank?

    location = scene["location"]
    raise InvalidWorld, "#{where}: the opening_scene names location #{location.inspect}, which this file does not declare" unless location_names.include?(location)
    raise InvalidWorld, "#{where}: the opening_scene is in #{location.inspect} but the story opens in #{opening_location_name.inspect}; the player reads it standing in the opening location" unless location == opening_location_name
    raise InvalidWorld, "#{where}: the opening_scene needs a `description` -- it is what the player reads first" if scene["description"].blank?

    cast = Array(scene["characters"])
    known = character_documents.map { |attributes| attributes.fetch("fullname") }
    unknown = cast - known
    raise InvalidWorld, "#{where}: the opening_scene casts #{unknown.join(", ")}, whom this file does not declare" if unknown.any?
  end

  def where
    source ? Pathname.new(source).basename.to_s : "world"
  end

  def existing_story
    return @existing_story if defined?(@existing_story)

    @existing_story = Story.find_by(title: story_document.fetch("title"))
  end

  # A location of this story, by the name the file gives it -- then by the name
  # the file USED to give it, and then by the place and the box the file draws
  # it in, which is how a room the ENGINE renamed is still recognized.
  #
  # `WorldSeed.find_location` owns all three passes and is shared with
  # `Story::Doctor` and `Story::Repair` on purpose: three readers of one
  # question that disagreed would report, repair and re-seed three different
  # worlds. Read its header for what each pass buys.
  #
  # THE FILE'S OWN DECLARATION IS HANDED OVER HERE rather than at each call
  # site, so every lookup this loader makes -- a room, a room's parent, the room
  # a character stands in -- widens the same way. `#validate!` refuses a file
  # whose own rooms collide on `WorldSeed.natural_key`, so there is never more
  # than one declaration to hand over.
  def find_location(story, name)
    WorldSeed.find_location(story, name, declared_locations)
  end

  # THE FILE'S OWN LOCATIONS BY `WorldSeed.natural_key`, handed over whole
  # rather than one declaration at a time: `WorldSeed.find_location`'s widest
  # pass reads the box off the declaration for the name it was asked about AND
  # the set of every name this document spoke for, and those two have to come
  # from one document or a row could be claimed twice. `#validate!` refuses a
  # file whose own rooms collide on that key, so the index is one to one.
  def declared_locations
    @declared_locations ||= location_documents.index_by { |attributes| WorldSeed.natural_key(attributes["name"]) }
  end

  # WHAT THIS LOAD CALLS A ROW THE FILE DECLARES: the file's name, which is the
  # rule, or the name the row already carries in the one case
  # `WorldSeed.keeps_its_own_name?` describes. Read on the row rather than on
  # the pass that found it, for the reason that predicate gives.
  def written_name(location, attributes, name)
    WorldSeed.keeps_its_own_name?(location, attributes) ? location.name : name
  end

  # A row recognized under a different written name, said out loud -- AND WHICH
  # WAY THE TWO NAMES WERE RECONCILED, because since `Location::RoomName` the
  # answer is not always the file's. The write itself is the caller's
  # `assign_attributes`; this only reports it, so a load that quietly renamed
  # something is not a shape this class has -- and a load that quietly DECLINED
  # to rename something would not be either, which is the second branch.
  def note_rename(kind, record, name, written: name)
    return unless record.persisted?
    return if record.name == name

    reconciled << if record.name == written
      "#{kind} #{record.name.inspect} is #{name.inspect} in the file, which is one of its place's provisional " \
        "numbers, so the row kept the name it has (##{record.id}, unchanged otherwise)"
    else
      "#{kind} #{record.name.inspect} is #{name.inspect} in the file, so the row was renamed rather " \
        "than a second #{kind} created beside it (##{record.id}, unchanged otherwise)"
    end
  end

  # A ROW A RE-SEED CREATED IN A WORLD SOMEBODY HAS PLAYED, which is the one
  # thing left that can still leave two of something. It is either a genuine
  # addition to the file or a rename `WorldSeed.natural_key` cannot see, and
  # nothing in the file distinguishes them -- so it is reported rather than
  # resolved, because the resolution would be a guess that destroyed play.
  def note_creation(kind, name)
    return unless @played

    warnings << "created #{kind} #{name.inspect}, which this story did not have. The world has been played, so if " \
                "that is a RENAME of #{kind == "location" ? "a room" : "something"} already in it, the old row is " \
                "still there with everything hanging off it -- `rake game:doctor` names a pair it can recognize"
  end

  # Has anybody played this world? Playthroughs, or a Scene that is not the
  # opening arrival -- the same line `WorldSeed::Exporter` draws between world
  # and progress.
  def played?(story)
    story.playthroughs.exists? || story.scenes.where(is_opening: false).exists?
  end

  def validate_perception!
    profile = story_document["perception_profile"]
    unless profile.nil? || profile == "walls_v1"
      raise InvalidWorld, "#{where}: unknown perception_profile #{profile.inspect}"
    end
    stance = story_document["starting_stance"]
    return if stance.nil?

    opening = location_documents.find { |room| room["opening"] }.fetch("name")
    unless profile && stance.is_a?(Hash) && stance["room"] == opening
      raise InvalidWorld, "#{where}: starting_stance needs walls_v1 and the opening room's name"
    end
  end

  def universe_document
    document.fetch("universe")
  end

  def story_document
    document.fetch("story")
  end

  def location_documents
    Array(document["locations"])
  end

  def connection_documents
    Array(document["connections"])
  end

  def character_documents
    Array(document["characters"])
  end

  def opening_scene_document
    document.fetch("opening_scene")
  end

  def mechanic_documents
    Array(document["mechanics"])
  end

  def quest_documents
    Array(document["quests"])
  end

  def schedule_documents
    Array(document["schedule"])
  end
end
