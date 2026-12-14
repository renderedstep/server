require "test_helper"

# THE COMMITTED VECTORS ARE WHAT THE RUBY CODE ANSWERS TODAY. Regenerated in
# memory and compared byte for byte, so a change to any rule they cover fails
# here until `rake engine:vectors` is run and the diff is committed with it.
# The engine's own portions (`EngineVectors::ENGINE_OWNED`) are not Ruby's to
# regenerate: they are vendored from the pinned engine (`bin/rails
# engine:vendored`).
class EngineVectorsTest < ActiveSupport::TestCase
  DIRECTORY = Rails.root.join(EngineVectors::DIRECTORY)

  test "the committed vectors match what the engine answers now" do
    stale = EngineVectors.files.reject { |name, body| DIRECTORY.join(name).exist? && DIRECTORY.join(name).read == body }

    assert_empty stale.keys, "run `bin/rails engine:vectors` and commit the diff; see docs/engine-vectors.md"
  end

  # The model registry is not dumped, and which id a model row takes depends
  # on which earlier test filled the table, so a chat's reference into it
  # would make the vectors depend on the order tests ran in.
  test "a reference into a table the dump skips is written as null" do
    EngineVectors.rolled_back do
      model = Model.create!(model_id: "vector-probe", name: "vector-probe", provider: "openrouter")
      Chat.new(purpose: "location", ruby_llm_model_id: model.id).save!(validate: false)

      assert_equal [ nil ], EngineVectors::Records.dump.fetch("chats").map { |row| row.fetch("ruby_llm_model_id") }
    end
  end

  test "every file in the directory is a portion that is generated here or vendored from the engine" do
    expected = (EngineVectors::PORTIONS.keys | EngineVectors::ENGINE_OWNED).map { |portion| "#{portion}.json" }.sort

    assert_equal expected, DIRECTORY.children.map { |path| path.basename.to_s }.sort
  end

  # `Location::SpotTest` pins this spot by hand; the vectors carry it too.
  test "the one-cell spot the model test pins is a vector" do
    one_cell = JSON.parse(DIRECTORY.join("spot.json").read).fetch("cases").first

    assert_equal({ "x" => 4, "y" => 9, "z" => 0, "width" => 1, "depth" => 1 }, one_cell.dig("input", "box"))
    assert_equal 1, one_cell.dig("input", "seed")
    assert_equal [ [ 4, 9 ] ], one_cell["output"]
  end

  # `Playthrough::GrammarTest` pins this throw by hand; the vectors carry it too.
  test "the throw the grammar test pins is a vector" do
    throw = JSON.parse(DIRECTORY.join("grammar.json").read).fetch("cases")
                .find { |one| one["input"] == { "world" => "office", "typed" => "/throw the daybook at Halkett Rowe" } }

    assert_equal "throw -> Ward Office 12 daybook at Halkett Rowe", throw.dig("output", "reading_first", "understood")
    assert_equal "grammar", throw.dig("output", "reading_first", "resolved_by")
  end

  # A line standing in a sweep world is the bench's alone: see
  # `EngineVectors::GrammarCorpus.stage`. The portion is the engine's, and the
  # engine adds cases of its own in worlds no corpus position stages -- `kin`,
  # where somebody is called "mother" (renderedstep/engine#109) -- so the
  # corpus is matched against the cases standing in its own positions.
  test "every line of the labelled classifier corpus in a seeded world is a vector" do
    corpus = Eval::Classifier.corpus.seeded
    positions = corpus.positions.map { |position| position.id.to_s }
    cases = JSON.parse(DIRECTORY.join("grammar_corpus.json").read).fetch("cases")

    assert_equal corpus.lines.map(&:id), cases.select { |one| positions.include?(one.dig("input", "world")) }.map { |one| one.dig("input", "id") }
  end

  # THE RUBY REFERENCE LOOP READS A NAME THE PLAYER CALLS SOMEBODY AS THE ENGINE
  # DOES. The engine owns these portions and wrote their `kin` cases itself
  # (renderedstep/engine#109), so nothing here regenerates them; each is read
  # back through `Playthrough::Classifier` and `Playthrough::Grammar` instead,
  # in the room its own `worlds` entry describes, and must answer the same.
  test "the Ruby reference answers the engine's cases where somebody is called a name" do
    intents = JSON.parse(DIRECTORY.join("classifier_intent.json").read)
    called = intents.fetch("cases").select { |one| one.dig("input", "world") == "kin" || one.dig("input", "target") == "your mother" }
    corpus = JSON.parse(DIRECTORY.join("grammar_corpus.json").read)
    lines = corpus.fetch("cases").select { |one| one.dig("input", "world") == "kin" }
    assert_operator called.size, :>, 1
    assert_operator lines.size, :>, 1

    called.group_by { |one| one.dig("input", "world") }.each do |world, cases|
      EngineVectors.rolled_back do
        classifier = EngineVectors::Room.build!(intents.dig("constants", "worlds").to_h.fetch(world)).classifier
        sets = [ classifier.exits_here, classifier.characters_here, classifier.items_here, classifier.items_carried ]
        offered = (Playthrough::IntentSchema::INTENTS + %w[other]).to_h { |action| [ action.to_sym, classifier.offered_for(action) ] }

        cases.each do |one|
          assert_equal one["output"], EngineVectors::ClassifierIntent.build(classifier, sets, offered, one["input"]), one["name"]
        end
      end
    end

    EngineVectors.rolled_back do
      classifier = EngineVectors::Room.build!(corpus.dig("constants", "worlds").to_h.fetch("kin")).classifier
      lines.each do |one|
        assert_equal one["output"], EngineVectors::GrammarCorpus.read(classifier, one.dig("input", "typed")), one["name"]
      end
    end
  end

  # The two System One requests the game keeps as fixtures are cases of the
  # portions the engine owns, so the engine is held to them.
  test "the two stored System One requests are vectors" do
    scored = JSON.parse(DIRECTORY.join("classifier_request.json").read).fetch("cases")
                 .find { |one| one["input"] == { "world" => "scored", "typed" => "ask Rowe and Perrin what happened at four o'clock" } }
    stored = JSON.parse(file_fixture("scored_classifier_request.json").read)

    assert_equal stored.fetch("state"), scored.dig("output", "state")
    assert_equal JSON.parse(file_fixture("volition_system_one_request.json").read),
                 JSON.parse(DIRECTORY.join("volition_request.json").read).fetch("cases").first.fetch("output")
  end

  test "the classifier and prompt sets' digests are the ones their digest tasks print" do
    cases = JSON.parse(DIRECTORY.join("request_identity.json").read).fetch("cases").index_by { |one| one["name"] }

    assert_equal Eval::Classifier::Version.offline, cases.fetch("classifier set").dig("output", "identity")
    assert_equal Eval::Prompt::RequestVersion.offline.fetch(:request_identity), cases.fetch("prompt set").dig("output", "identity")
  end

  test "each file declares the format and version it is written in" do
    (EngineVectors::PORTIONS.keys | EngineVectors::ENGINE_OWNED).each do |portion|
      document = JSON.parse(DIRECTORY.join("#{portion}.json").read)

      assert_equal [ EngineVectors::FORMAT, EngineVectors::FORMAT_VERSION, portion ],
                   document.values_at("format", "version", "portion")
    end
  end
end
