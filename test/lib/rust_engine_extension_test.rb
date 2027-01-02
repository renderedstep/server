require "test_helper"

# THE REAL EXTENSION, when it is built (`bin/rails engine:build`); skipped
# otherwise. CI's test job builds it before the suite runs, and the engine
# sweep (`test/lib/engine_sweep_test.rb`) fails outright without it.
class RustEngineExtensionTest < ActiveSupport::TestCase
  # The engine reads what Ruby committed, on scratch copies of this database,
  # so nothing here may sit inside the suite's transaction.
  self.use_transactional_tests = false

  setup do
    skip "the Rust engine's extension is not built (bin/rails engine:build)" if Playthrough::RustEngine.extension.nil?
  end

  test "it opens this schema" do
    database = File.expand_path(ApplicationRecord.connection_db_config.database, Rails.root)
    answer = JSON.parse(RenderedStep.play(database, 0, "/look", nil))

    assert_equal "no_such_playthrough", answer.dig("error", "kind"), answer.inspect
    assert_operator ActiveRecord::Base.connection_pool.migration_context.current_version.to_s, :>=, RenderedStep::SCHEMA_VERSION
  end

  test "the line that lets the game act is the engine's own" do
    assert_equal RenderedStep::ACT_LINE, Playthrough::RustEngine::ACT_LINE
  end

  test "every failure is an answer, never an exception or a panic" do
    missing = JSON.parse(RenderedStep.submit("/nonexistent/game.sqlite3", 1, "/look", "t", "{}"))
    assert_equal "database", missing.dig("error", "kind")

    garbled = JSON.parse(RenderedStep.submit("/nonexistent/game.sqlite3", 1, "/look", "t", "not json"))
    assert_equal "panicked", garbled.dig("error", "kind")

    assert_equal "database", JSON.parse(RenderedStep.play("/nonexistent/game.sqlite3", 1, "/look", nil)).dig("error", "kind")
    assert_equal "database", JSON.parse(RenderedStep.act("/nonexistent/game.sqlite3", 1, "t", false, "{}")).dig("error", "kind")
    assert_equal "database", JSON.parse(RenderedStep.facts_card("/nonexistent/game.sqlite3", 1, 1)).dig("error", "kind")
    assert_equal "database", JSON.parse(RenderedStep.write_paragraph("/nonexistent/game.sqlite3", 1, 1, "x", "owner")).dig("error", "kind")
    assert_equal "unsupported", JSON.parse(RenderedStep.write_paragraph("/nonexistent/game.sqlite3", 1, 1, "x", "everyone")).dig("error", "kind")
    assert_equal "database", JSON.parse(RenderedStep.revise_paragraph("/nonexistent/game.sqlite3", 1, 1, "kept", "", "owner")).dig("error", "kind")
    assert_equal "unsupported", JSON.parse(RenderedStep.revise_paragraph("/nonexistent/game.sqlite3", 1, 1, "sung", "x", "owner")).dig("error", "kind")
    assert_equal "unsupported", JSON.parse(RenderedStep.revise_paragraph("/nonexistent/game.sqlite3", 1, 1, "edited", "x", "everyone")).dig("error", "kind")
    assert_equal "database", JSON.parse(RenderedStep.revise_line("/nonexistent/game.sqlite3", 1, 1, 1, "kept", "", "owner")).dig("error", "kind")
    assert_equal "unsupported", JSON.parse(RenderedStep.revise_line("/nonexistent/game.sqlite3", 1, 1, 1, "sung", "x", "owner")).dig("error", "kind")
    assert_equal "unsupported", JSON.parse(RenderedStep.revise_line("/nonexistent/game.sqlite3", 1, 1, 1, "edited", "x", "everyone")).dig("error", "kind")
    assert_equal "database", JSON.parse(RenderedStep.noticed_findings("/nonexistent/game.sqlite3", 1)).dig("error", "kind")
    assert_equal "database", JSON.parse(RenderedStep.material_findings("/nonexistent/game.sqlite3", 1)).dig("error", "kind")
    assert_equal "database", JSON.parse(RenderedStep.layout_findings("/nonexistent/game.sqlite3", 1)).dig("error", "kind")
    assert_equal "database", JSON.parse(RenderedStep.start("/nonexistent/game.sqlite3", 1, "player_narrates")).dig("error", "kind")
    assert_equal "unsupported", JSON.parse(RenderedStep.start("/nonexistent/game.sqlite3", 1, "sung")).dig("error", "kind")
  end

  test "a script walked on the Rust engine passes every gate" do
    script = EngineSweep.scripts.find { |candidate| candidate.name == "a-thing-can-be-thrown" }

    assert_equal [ [] ], EngineSweep::RustGates.check([ script ]).map(&:problems)
  end

  test "a newer schema that changes a table the engine writes is refused in the engine's words" do
    script = EngineSweep.scripts.find { |candidate| candidate.name == "a-thing-can-be-thrown" }
    before = Playthrough::RustEngine.failures.fetch("schema_changed", 0)
    finished = []

    Dir.mktmpdir do |directory|
      file = File.join(directory, "newer.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      engine = EngineSweep::Parity::InProcess.new(:rust)
      error = assert_raises(Playthrough::RustEngine::EngineError) do
        engine.on_file(file) do
          walk = EngineSweep::Walk.new(script)
          walk.prepare!
          ActiveRecord::Base.connection.execute("INSERT INTO schema_migrations (version) VALUES ('99990101000000')")
          # A trigger on a table the engine writes, which it would not know fires.
          ActiveRecord::Base.connection.execute(<<~SQL)
            CREATE TRIGGER a_newer_rule AFTER INSERT ON playthrough_commands BEGIN SELECT 1; END
          SQL
          game = walk.game_of(script.steps.first.player)
          Playthrough::RustEngine.replaying([]) do
            Playthrough::Session.new(game).play("/look", request_token: "newer-schema", on_finish: ->(ending) { finished << ending })
          end
        end
      end

      assert_equal "schema_changed", error.kind
    end
    assert_match "a_newer_rule", finished.sole.error
    assert_equal before + 1, Playthrough::RustEngine.failures["schema_changed"]
  end

  # A BREAK DIE IS A ROLL, read off the receipt the engine keeps in the turn's
  # journal: the brittle tar pot thrown at the shed's door comes down on a
  # floor, short of the door or through it, and throws the break die, and the
  # finish reports its face against the share it breaks on, broken at or
  # under it.
  test "a break die the engine threw is one of the turn's rolls" do
    script = EngineSweep.scripts.find { |candidate| candidate.name == "a-throw-can-fall-short" }
    walked = script.steps.select { |step| step.id == "into-the-ropewalk" }

    Dir.mktmpdir do |directory|
      file = File.join(directory, "rolls.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      EngineSweep::Parity::InProcess.new(:rust).on_file(file) do
        walk = EngineSweep::Walk.new(script)
        walk.prepare!
        walked.each { |step| walk.play_step(step) }
        game = walk.game_of(walked.sole.player)
        Playthrough::RustEngine.replaying([]) do
          Playthrough::Session.new(game).play("/throw tar pot at The Tarring Shed", request_token: "rolls")
        end
        command = game.commands.find_by!(request_token: "rolls")

        rolled = Protocol::V1.rolls(command, command.result_scene).select { |roll| roll[:kind] == "break" }
        assert_equal 1, rolled.size, command.journal.inspect
        assert_equal 6, rolled.sole[:die]
        pot = game.items.find_by!(name: "tar pot")
        assert_equal rolled.sole[:result] <= rolled.sole[:target], pot.disposition == "broken"
      end
    end
  end

  # A CHECK IS A ROLL TOO. A throw makes its thrower's strength check before
  # anything lands, and the engine keeps that check's receipt in the turn's
  # `checks` journal step; the finish reports its d20 against the target, and
  # ahead of the break die, as `Protocol::V1#rolls` orders them.
  test "a check the engine threw is one of the turn's rolls" do
    script = EngineSweep.scripts.find { |candidate| candidate.name == "a-throw-can-fall-short" }
    walked = script.steps.select { |step| step.id == "into-the-ropewalk" }

    Dir.mktmpdir do |directory|
      file = File.join(directory, "checks.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      EngineSweep::Parity::InProcess.new(:rust).on_file(file) do
        walk = EngineSweep::Walk.new(script)
        walk.prepare!
        walked.each { |step| walk.play_step(step) }
        game = walk.game_of(walked.sole.player)
        Playthrough::RustEngine.replaying([]) do
          Playthrough::Session.new(game).play("/throw tar pot at The Tarring Shed", request_token: "checks")
        end
        command = game.commands.find_by!(request_token: "checks")

        rolled = Protocol::V1.rolls(command, command.result_scene)
        assert_equal "check", rolled.first[:kind], command.journal.inspect
        check = rolled.select { |roll| roll[:kind] == "check" }.sole
        assert_equal Character::CHECK_DIE, check[:die]
        assert_includes 1..Character::CHECK_DIE, check[:result]
        assert_kind_of Integer, check[:target]
      end
    end
  end

  # THE CLASSIFIER'S LOCAL READER, over a real socket, with the live models
  # document a turn builds from the environment: the engine posts its request
  # to the address, names the weights by digest, and plays what comes back. No
  # address is the reader down, refused in the engine's words, and never a
  # model call: there is no key here, so a model call would fail the turn.
  test "a free-typed line is read by the local reader at its address, and refused without one" do
    script = EngineSweep.scripts.find { |candidate| candidate.name == "two-readers-of-one-typed-line" }
    posted = Queue.new
    reader = TCPServer.new("127.0.0.1", 0)
    answering = Thread.new do
      loop do
        client = reader.accept
        head = +""
        head << client.gets until head.end_with?("\r\n\r\n")
        request = JSON.parse(client.read(head[/content-length: (\d+)/i, 1].to_i))
        posted << request
        # Every question answered, as the model does: a take it reads as absent.
        answers = request.fetch("questions").to_h do |id, question|
          next [ id, { type: "noul", noul: id == "target_present" ? 0.04 : 0.0 } ] if question["type"] == "noul"

          [ id, { type: "choice", choice: id == "intent" ? "take" : "nothing" } ]
        end
        body = { answers: answers, usage: { cost: 0 } }.to_json
        client.write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}")
        client.close
      end
    end

    Dir.mktmpdir do |directory|
      file = File.join(directory, "local.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      File.binwrite(File.join(directory, "pointer.pt"), "weights")
      EngineSweep::Parity::InProcess.new(:rust).on_file(file) do
        walk = EngineSweep::Walk.new(script)
        walk.prepare!
        game = walk.game_of(script.steps.first.player)

        with_reader("http://127.0.0.1:#{reader.addr[1]}/", directory) do
          refusal = Playthrough::RustEngine.submit(game, "take the brass key", "absent")["turned"]["refusal"]
          assert_equal "unresolved", refusal["kind"], refusal.inspect
          assert_includes refusal["offer"], "red coin"
        end
        request = posted.pop
        assert_equal "pointer-#{Digest::SHA256.hexdigest("weights").first(16)}", request["model"]
        assert_equal "take the brass key", request.dig("state", "player_action")

        with_reader(nil, directory) do
          refusal = Playthrough::RustEngine.submit(game, "take the brass key", "down")["turned"]["refusal"]
          assert_equal "unreadable", refusal["kind"]
          assert_match(/slash menu lists them/, refusal["fact"])
        end
      end
    end
  ensure
    answering&.kill
    reader&.close
  end

  # THE PROSE ROUTE (`ProseRoute`, ext/renderedstep/src/prose.rs), against a
  # stand-in for the hub on a port the system picks: the narration of an inspect
  # goes there with the hub's key, the route's model, the thinking off and the
  # cap, streams back to the block, and is filed under the model that wrote
  # it. With no OpenRouter key in the suite, nothing else could be asked.
  test "with the prose route on, a turn's narration is the hub's, filed under its model" do
    script = EngineSweep.scripts.find { |candidate| candidate.name == "a-thing-can-be-thrown" }
    hub, posted, answering = prose_hub([ "The lamp ", "gutters." ])

    Dir.mktmpdir do |directory|
      file = File.join(directory, "prose.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      EngineSweep::Parity::InProcess.new(:rust).on_file(file) do
        walk = EngineSweep::Walk.new(script)
        walk.prepare!
        game = walk.game_of(script.steps.first.player)
        chunks = []

        answer = with_prose_route("http://127.0.0.1:#{hub.addr[1]}/v1") do
          Playthrough::RustEngine.submit(game, "/inspect ward stamp", "prose") { |chunk| chunks << chunk }
        end

        assert_nil answer["error"], answer.inspect
        assert_equal "The lamp gutters.", chunks.join
        request = posted.pop
        assert_equal "POST /v1/chat/completions", request[:line]
        assert_equal "Bearer a-test-hub-key", request[:authorization]
        assert_equal [ "claude-haiku-5-5", true, "none", ProseRoute::MAX_TOKENS ],
                     request[:body].values_at("model", "stream", "reasoning_effort", "max_tokens")
        assert posted.empty?, "the inspect asked nothing else"
        assert_equal "claude-haiku-5-5", Chat.where(playthrough: game, purpose: "narration").sole.model_id_string
      end
    end
  ensure
    answering&.kill
    hub&.close
  end

  # A look the narrator could not write is told in the engine's own words, as
  # any failed narration is; the hub was the only thing asked.
  test "a hub that refuses its key leaves the turn in the engine's own words, and asks nothing else" do
    script = EngineSweep.scripts.find { |candidate| candidate.name == "a-thing-can-be-thrown" }
    hub, posted, answering = prose_hub(nil)

    Dir.mktmpdir do |directory|
      file = File.join(directory, "refused.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      EngineSweep::Parity::InProcess.new(:rust).on_file(file) do
        walk = EngineSweep::Walk.new(script)
        walk.prepare!
        game = walk.game_of(script.steps.first.player)

        answer = with_prose_route("http://127.0.0.1:#{hub.addr[1]}/v1") do
          Playthrough::RustEngine.submit(game, "/inspect ward stamp", "refused")
        end

        assert_nil answer["error"], answer.inspect
        scene = Scene.find(answer.dig("turned", "scene"))
        assert scene.engine_fallback, "the narration failed, so the engine told it"
        assert_match "ward stamp", scene.description
        assert_equal "Bearer a-test-hub-key", posted.pop[:authorization]
        assert posted.empty?, "nothing but the hub was asked"
      end
    end
  ensure
    answering&.kill
    hub&.close
  end

  # TWO COPIES OF SQLITE IN ONE PROCESS, the `sqlite3` gem's and the
  # extension's, on one file in write-ahead-log mode. The engine's connection
  # closing must leave the log to this process's own connection: a checkpoint
  # on close deleted it, and the write Ruby made next went into a file no other
  # connection could see.
  test "what Ruby writes after the engine has closed on the file is what everybody reads" do
    script = EngineSweep.scripts.find { |candidate| candidate.name == "a-thing-can-be-thrown" }

    Dir.mktmpdir do |directory|
      file = File.join(directory, "shared.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      EngineSweep::Parity::InProcess.new(:rust).on_file(file) do
        walk = EngineSweep::Walk.new(script)
        walk.prepare!
        game = walk.game_of(script.steps.first.player)
        assert_equal "wal", ActiveRecord::Base.connection.select_value("PRAGMA journal_mode")

        Playthrough::RustEngine.play(game, "/look")
        game.update!(updated_at: Time.utc(2031, 1, 2, 3, 4, 5))

        other = SQLite3::Database.new(file, readonly: true)
        assert_equal "2031-01-02 03:04:05", other.get_first_value("SELECT updated_at FROM playthroughs WHERE id = ?", game.id).to_s[0, 19]
        other.close
      end
    end
  end

  test "a glance is read off a copy, and leaves the file as it found it" do
    script = EngineSweep.scripts.find { |candidate| candidate.name == "a-thing-can-be-thrown" }

    Dir.mktmpdir do |directory|
      file = File.join(directory, "glanced.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      EngineSweep::Parity::InProcess.new(:rust).on_file(file) do
        walk = EngineSweep::Walk.new(script)
        walk.prepare!
        game = walk.game_of(script.steps.first.player)
        before = Dir.children(directory).sort

        glance = Playthrough::Session.new(game).glance
        assert_equal game.current_location.name, glance.room.name
        assert_equal before, Dir.children(directory).sort
      end
    end
  end

  test "a room that stands on its own is boxed at its own origin, sized by the engine" do
    room = Location.new(id: 7, story_id: 3, kind: "forest")
    box = Playthrough::RustEngine.own_box(room)

    assert_equal [ 0, 0, 0 ], box.values_at("x", "y", "z")
    assert_operator box.fetch("width"), :positive?
    assert_equal box, Playthrough::RustEngine.own_box(room), "the size is rolled on the room's own row"
  end

  # The post-pull step on a stored world: a dry run writes nothing, the run
  # lays out every room that stands on its own, and a second run finds nothing.
  test "the layout step lays out the stored rooms of every story, once" do
    Dir.mktmpdir do |directory|
      file = File.join(directory, "laid.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      EngineSweep::Parity::InProcess.new(:rust).on_file(file) do
        world = Rails.root.join("lib/engine_sweep/worlds/the-ropewalk-at-saltmarsh.yml")
        story = WorldSeed::Loader.new(WorldSeed.parse(world.read)).load!
        alone = story.locations.where(parent_location_id: nil).reject(&:interior?)
        assert_predicate alone, :any?

        dry = Update::Steps::LayOutRooms.new(dry_run: true).call
        assert_match(/\A#{story.title}: would lay out #{alone.size} room/, dry.lines.sole)
        assert alone.none? { |room| room.reload.placed? }

        assert_equal dry.lines.sole.sub("would lay out", "laid out"), Update::Steps::LayOutRooms.new.call.lines.sole
        assert alone.all? { |room| room.reload.own_plane? }
        assert_predicate Update::Steps::LayOutRooms.new.call, :nothing_to_do?
        assert_not_includes Story::Doctor.new(story).findings.map(&:code), :room_without_a_layout
      end
    end
  end

  # The post-pull wear step on a stored world: a dry run writes nothing, the
  # run marks every thing whose name is a garment and no other, and a second
  # run finds nothing.
  test "the wear step marks the stored garments of every story, once" do
    Dir.mktmpdir do |directory|
      file = File.join(directory, "worn.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      EngineSweep::Parity::InProcess.new(:rust).on_file(file) do
        world = Rails.root.join("lib/engine_sweep/worlds/the-ropewalk-at-saltmarsh.yml")
        story = WorldSeed::Loader.new(WorldSeed.parse(world.read)).load!
        room = story.locations.first
        made = ->(name) { room.items.create!(name: name, description: "A #{name}.", tier: "portable", bulk: "handy") }
        cloak = made.("tattered wool cloak")
        boots = made.("Boots")
        crate = made.("box of gloves")

        dry = Update::Steps::MarkWearable.new(dry_run: true).call
        line = dry.lines.find { |said| said.start_with?("#{story.title}:") }
        assert_includes line, "##{cloak.id} tattered wool cloak on the outer"
        assert_includes line, "##{boots.id} Boots on the feet"
        assert_not_includes line, crate.name
        assert_nil cloak.reload.wear

        Update::Steps::MarkWearable.new.call
        assert_equal %w[outer feet], [ cloak.reload.wear, boots.reload.wear ]
        assert_nil crate.reload.wear
        assert_predicate Update::Steps::MarkWearable.new.call, :nothing_to_do?
      end
    end
  end

  # A HANDMADE WORLD STORED BEFORE IT HAD A LAYOUT, BROUGHT UP TO DATE, IS THE
  # WORLD A FRESH SEED WRITES: the step's engine call and the loader's own
  # lay out give every room, thing and person the same numbers.
  test "the layout step and a fresh seed lay a handmade world out alike" do
    Dir.mktmpdir do |directory|
      file = File.join(directory, "seeded.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      EngineSweep::Parity::InProcess.new(:rust).on_file(file) do
        WorldSeed.files.each do |path|
          story = WorldSeed::Loader.new(WorldSeed.parse(File.read(path))).load!
          assert_predicate Update::Steps::LayOutRooms.new.call, :changed?, File.basename(path)
          stepped = layout_of(story)

          WorldSeed::Loader.load_file(path)

          assert_equal stepped, layout_of(story), File.basename(path)
          # A floor is a place and not a room: its rooms are laid out on the
          # turn somebody first walks in, by neither of these.
          rooms = stepped[:rooms].except(*story.locations.joins(:floor).pluck(:name))
          assert rooms.values.all?(&:present?), File.basename(path)
        end
      end
    end
  end

  # The post-pull town step on a stored world: a dry run writes nothing, the
  # run lays every town's streets, square and lots out, a second run finds
  # nothing, and the room layouts then leave the town alone. Its way in is
  # its square, never The Smithy, a building of it with a lower id. Laid out
  # on the sweep's own ids (`EngineSweep::Walk.pin_ids!`): the plan is drawn
  # on the town's row ids, so without them it would be whichever plan the ids
  # the worker's earlier tests left happened to draw.
  test "the town step lays out every town once, before the rooms" do
    Dir.mktmpdir do |directory|
      file = File.join(directory, "town.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      EngineSweep::Parity::InProcess.new(:rust).on_file(file) do
        EngineSweep::Walk.pin_ids!
        story = WorldSeed::Loader.new(WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-town-of-three-streets.yml").read)).load!
        town = story.locations.find_by!(name: "Thornwick")

        dry = Update::Steps::LayOutTowns.new(dry_run: true).call
        assert_match(/\A#{story.title}: would lay out Thornwick \(4 streets, \d+ lots\)\z/, dry.lines.sole)
        assert_not town.town.laid_out?

        assert_equal dry.lines.sole.sub("would lay out", "laid out"), Update::Steps::LayOutTowns.new.call.lines.sole
        assert_predicate Update::Steps::LayOutTowns.new.call, :nothing_to_do?

        streets = town.town.streets_laid_out.to_a
        assert_equal [ Town::SQUARE, Town::STREET, "courtyard", Town::STREET ], streets.map(&:kind)
        assert_equal streets.first, Location::Interior.way_in(town.reload)
        assert_includes streets.first.exits.map(&:name), "The North Road"
        assert town.town.planned?, "the plan the engine drew is kept"
        assert_equal streets.map(&:name), town.town.strips.map(&:name), "one room a strip, under the strip's name"
        streets.each do |street|
          assert street.x + street.width <= town.width && street.y + street.depth <= town.depth,
                 "#{street.name} stands inside the town's footprint, which the drawing keeps or outgrows"
        end

        Update::Steps::LayOutRooms.new.call
        assert_nil town.reload.box, "a laid-out town is a place, never a room standing on its own"
        assert_empty Story::Doctor.new(story).findings.map(&:code) &
                     %i[town_doorway_left_on_the_town town_with_more_than_it_can_front street_past_four_doorways]
      end
    end
  end

  # THE MAP DRAWS EACH BUILDING WHERE THE STREET'S WRITER IS TOLD IT STANDS.
  # Laid out on the sweep's own ids (`EngineSweep::Walk.pin_ids!`), the town
  # is drawn a plan and kept, and the map draws it as a town plan: each
  # building on its plot, on the side of the square the engine's request for
  # the square says (the a-town-laid-out-before-it-is-written script: "The
  # Inn and The Shrine, which front it on the north side; The Smithy, which
  # fronts it on the south side"), since both read the plot's side.
  test "the map draws a drawn town's buildings on the sides its streets are told" do
    script = EngineSweep.scripts.find { |candidate| candidate.name == "a-town-laid-out-before-it-is-written" }
    Dir.mktmpdir do |directory|
      file = File.join(directory, "frontages.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      EngineSweep::Parity::InProcess.new(:rust).on_file(file) do
        walk = EngineSweep::Walk.new(script)
        walk.send(:pin_ids!)
        story = walk.send(:load_world!)
        Update::Steps::LayOutTowns.new.call

        map = Story::Map.new(story)
        plan = map.town_plans.sole
        assert_equal "Thornwick", plan.name
        assert_equal [ "the square", "the east way", "the east yard", "the east alley" ], plan.stretches.map { |stretch| stretch.room.name }
        square = plan.grounds.first
        assert_equal "the square", square.name

        sides = plan.buildings.select(&:named).to_h { |building| [ building.name, [ building.plot.strip, building.plot.side ] ] }
        assert_equal({ "The Inn" => [ 0, "north" ], "The Shrine" => [ 0, "north" ], "The Smithy" => [ 0, "south" ] }, sides)
        plan.buildings.select(&:named).each do |building|
          edge = building.plot.side == "north" ? building.y + building.height : building.y
          assert_equal(building.plot.side == "north" ? square.y : square.y + square.height, edge,
                       "#{building.name} stands against the square's #{building.plot.side} edge")
        end
        assert_empty map.floor_plans.map { |drawn| drawn.place.name } & [ "Thornwick" ], "a drawn town is drawn as a town, never as a floor"
      end
    end
  end

  # A PLANNED TOWN, laid out by the same step from its plan: the row cut into
  # two stretches, each plot written back with its stretch and lot, and a
  # building laid out before the plan turned to its frontage, the world's
  # things in its rooms placed again inside the boxes they moved to.
  test "the town step lays a planned town out from its plan and places again what a turned building moved" do
    Dir.mktmpdir do |directory|
      file = File.join(directory, "planned.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      EngineSweep::Parity::InProcess.new(:rust).on_file(file) do
        story = WorldSeed::Loader.new(WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-planned-town.yml").read)).load!
        town = story.locations.find_by!(name: "Ashby").town
        chapel = story.locations.find_by!(name: "The Chapel")
        # Laid out before its plan, its entry along the east wall: its plot
        # fronts the yard on the yard's east side, so the chapel's frontage
        # wall is its west one.
        nave = create(:location, :stub, story: story, name: "The Chapel nave", parent_location: chapel, x: 4, y: 0, z: 0, width: 6, depth: 10)
        vestry = create(:location, :stub, story: story, name: "The Chapel vestry", parent_location: chapel, x: 0, y: 0, z: 0, width: 4, depth: 10)
        candle = create(:item, location: nave, character: nil, name: "candle", x: 9, y: 9)

        line = Update::Steps::LayOutTowns.new.call.lines.sole
        assert_match(/Ashby \(5 streets, 5 lots\); 2 room\(s\) turned to their frontage, 1 spot\(s\) placed again\z/, line)

        assert_equal [ [ 0, 6 ], [ 6, 4 ] ], [ nave.reload, vestry.reload ].map { |room| [ room.x, room.width ] }
        assert nave.box.contains?(Location::Spot.new(x: candle.reload.x, y: candle.y)), "the candle stands in the nave's new box"
        assert_equal Location::Placement.in_the_world(nave, candle), { x: candle.x, y: candle.y }

        streets = town.streets_laid_out.to_a
        assert_equal [ Town::SQUARE, Town::STREET, Town::STREET, Town::STREET, "courtyard" ], streets.map(&:kind)
        assert_equal [ streets[1] ] * 3 + [ streets[2] ] * 3 + [ streets[4] ], town.plots.reload.map(&:street)
        assert town.plots.all?(&:building), "every plot stands a building: the world's or the lot dealt onto it"
        assert_empty Story::Doctor.new(Story.find(story.id)).findings.map(&:code) &
                     %i[street_past_four_doorways building_with_no_plot building_off_its_plot plots_overlap]
      end
    end
  end

  # A HELD ROOM A NAMED STRIP IS, moved into the town by the same step: its
  # words kept, its doorway to the town place gone, the world's person in it
  # placed again by the engine, and a game's own copy its new box no longer
  # holds placed again here.
  test "the town step moves a held room a strip names into the town, and places again what stands in it" do
    Dir.mktmpdir do |directory|
      file = File.join(directory, "named.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      EngineSweep::Parity::InProcess.new(:rust).on_file(file) do
        story = WorldSeed::Loader.new(WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-town-of-named-strips.yml").read)).load!
        yard = story.locations.find_by!(name: "The Mill Yard")
        words = yard.description
        playthrough = create(:playthrough, story: story)
        sack = create(:item, location: yard, character: nil, playthrough: playthrough, name: "sack of flour", x: 2, y: 2)

        line = Update::Steps::LayOutTowns.new.call.lines.sole
        assert_match(/Brindle \(3 streets, 2 lots\); 1 held room\(s\) moved into their town, 1 spot\(s\) placed again\z/, line)

        town = story.locations.find_by!(name: "Brindle")
        yard.reload
        assert_equal [ town, 0, 20, 20, 14, "courtyard", words ], [ yard.parent_location, yard.x, yard.y, yard.width, yard.depth, yard.kind, yard.description ]
        assert_equal [ "The Mill Yard", "the long row", "the market square" ], town.town.streets_laid_out.map(&:name).sort
        assert_not_includes yard.connected_locations, town
        hobb = story.characters.find_by!(fullname: "Hobb")
        assert_equal Location::Placement.in_the_world(yard, hobb), { x: hobb.x, y: hobb.y }
        assert yard.box.contains?(Location::Spot.new(x: sack.reload.x, y: sack.y)), "the game's sack stands in the yard's new box"
      end
    end
  end

  # A LAID-OUT PLANNED TOWN'S EXPORT LOADS BACK. A building the town took by
  # a connection is joined, once laid out, to the street its plot fronts and
  # not to the town, and the file says so; it is still the town's building.
  test "a laid-out planned town whose building it took by a connection loads back from its own export" do
    Dir.mktmpdir do |directory|
      file = File.join(directory, "planned-export.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      EngineSweep::Parity::InProcess.new(:rust).on_file(file) do
        world = WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-planned-town.yml").read)
        world["locations"].find { |row| row["name"] == "The Chapel" }.delete("parent")
        world["connections"] << { "between" => [ "The Chapel", "Ashby" ], "distance" => "adjacent", "travel_method" => "walking" }
        story = WorldSeed::Loader.new(world).load!
        Update::Steps::LayOutTowns.new.call

        document = WorldSeed::Exporter.new(Story.find(story.id)).document
        assert_not(document["connections"].any? { |row| row["between"].sort == [ "Ashby", "The Chapel" ] })
        document["story"]["title"] = "A Planned Town Again"
        again = WorldSeed::Loader.new(WorldSeed.parse(WorldSeed.dump(document))).load!
        assert_equal "The Chapel", again.locations.find_by!(name: "Ashby").town.plots.last.building.name
      end
    end
  end

  # THE MAP DRAWS A PLANNED TOWN FROM ITS ROWS: the plan before anything is
  # laid out, and its stretches inside its strips after; each plotted
  # building on its plot, not as a frontage bar.
  test "the map draws a planned town's strips and plots before and after it is laid out" do
    Dir.mktmpdir do |directory|
      file = File.join(directory, "planned-map.sqlite3")
      EngineSweep::Parity.copy_database!(file)
      EngineSweep::Parity::InProcess.new(:rust).on_file(file) do
        story = WorldSeed::Loader.new(WorldSeed.parse(Rails.root.join("lib/engine_sweep/worlds/a-planned-town.yml").read)).load!
        drawn = ->(of) { Story::Map.new(of).measured_plans.find { |plan| plan.name == "Ashby" } }

        before = drawn.call(story).storeys.sole
        assert_empty before.rooms
        assert_equal %w[square street street courtyard], before.strips.map(&:kind)
        assert_equal [ "The Cooper's Cottage", "house", "house", "house", "house", "house", "The Chapel" ], before.plots.map(&:label)
        cottage = before.plots.first
        assert_equal [ 21 * Story::Map::PACE, 0, 24 * Story::Map::PACE, 6 * Story::Map::PACE ],
                     [ cottage.x, cottage.y, cottage.door_x, cottage.door_y ]

        Update::Steps::LayOutTowns.new.call
        after = drawn.call(Story.find(story.id)).storeys.sole
        assert_equal 5, after.rooms.size
        assert_equal [ "The Cooper's Cottage", "the first house" ], after.plots.first(2).map(&:label)
        assert_empty after.frontages, "every building of it stands on a plot"
        html = ApplicationController.render(partial: "map/floor_plan", locals: { interior: drawn.call(Story.find(story.id)) })
        assert_equal 4, html.scan("class=\"plan-strip").size
        assert_equal 7, html.scan("class=\"plan-door\"").size
        assert_includes html, "The Chapel stands on plot 6, east of its street"
      end
    end
  end

  private

  def layout_of(story)
    {
      rooms: story.locations.reload.to_h { |room| [ room.name, room.box ] },
      items: Item.templates.where(location: story.locations).order(:id).pluck(:name, :x, :y),
      people: story.characters.reload.order(:id).pluck(:fullname, :x, :y)
    }
  end

  # A stand-in for the Claude hub: each request is kept (its request line, its
  # bearer, its body) and answered with `chunks` as a chat completions stream,
  # or with a 401 when there are none.
  def prose_hub(chunks)
    posted = Queue.new
    hub = TCPServer.new("127.0.0.1", 0)
    answering = Thread.new do
      loop do
        client = hub.accept
        head = +""
        head << client.gets until head.end_with?("\r\n\r\n")
        posted << { line: head.lines.first.split[0, 2].join(" "), authorization: head[/^authorization: (.*?)\r$/i, 1],
                    body: JSON.parse(client.read(head[/content-length: (\d+)/i, 1].to_i)) }
        if chunks
          events = chunks.map { |chunk| { choices: [ { delta: { content: chunk } } ] } } +
                   [ { choices: [ { delta: {}, finish_reason: "stop" } ], usage: { prompt_tokens: 9, completion_tokens: 4 } } ]
          stream = events.map { |event| "data: #{event.to_json}\n\n" }.join + "data: [DONE]\n\n"
          client.write("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nConnection: close\r\n\r\n#{stream}")
        else
          body = { error: { message: "no such key" } }.to_json
          client.write("HTTP/1.1 401 Unauthorized\r\nContent-Type: application/json\r\n" \
                       "Content-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}")
        end
        client.close
      end
    end
    [ hub, posted, answering ]
  end

  # The prose route on, at `url`, for a live models document the sweep's guard
  # would refuse; the suite has no OpenRouter key, so the hub is all there is.
  def with_prose_route(url)
    names = [ ProseRoute::ROUTE_VARIABLE, ProseRoute::URL_VARIABLE, ProseRoute::KEY_VARIABLE, ProseRoute::MODEL_VARIABLE ]
    saved = ENV.to_h.slice(*names)
    guard = Playthrough::RustEngine.live_models_guard
    Playthrough::RustEngine.live_models_guard = nil
    ENV.update(ProseRoute::ROUTE_VARIABLE => ProseRoute::HUB, ProseRoute::URL_VARIABLE => url,
               ProseRoute::KEY_VARIABLE => "a-test-hub-key")
    ENV.delete(ProseRoute::MODEL_VARIABLE)
    assert_not_predicate Playthrough::RustEngine, :model_configured?
    yield
  ensure
    Playthrough::RustEngine.live_models_guard = guard
    names.each { |name| ENV.delete(name) }
    ENV.update(saved)
  end

  # A live models document, which the sweep's guard refuses: with no key in
  # the suite's environment it names no model, only the local reader.
  def with_reader(url, weights)
    saved = ENV.to_h.slice("POINTER_CLASSIFIER_URL", "POINTER_CLASSIFIER_WEIGHTS")
    guard = Playthrough::RustEngine.live_models_guard
    Playthrough::RustEngine.live_models_guard = nil
    url ? ENV["POINTER_CLASSIFIER_URL"] = url : ENV.delete("POINTER_CLASSIFIER_URL")
    ENV["POINTER_CLASSIFIER_WEIGHTS"] = weights
    assert_not_predicate Playthrough::RustEngine, :model_configured?
    yield
  ensure
    Playthrough::RustEngine.live_models_guard = guard
    ENV.delete("POINTER_CLASSIFIER_URL")
    ENV.delete("POINTER_CLASSIFIER_WEIGHTS")
    ENV.update(saved)
  end
end
