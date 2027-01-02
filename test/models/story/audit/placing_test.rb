require "test_helper"

# THE PLACING GRAMMAR AGAINST THE HAND LABELS, AND A FEW SENTENCES ONE AT A TIME.
#
# THE INTENT is TA-101's part bench-check: read where a generated room's words
# put things, and say how often that reading is wrong. The hand labels are
# `test/fixtures/files/placing_labels.yml`; this runs the grammar over the
# stored baseline sets and the seed worlds and fails when it reads a phrase nobody
# labelled or stops reading one somebody did, so the counts in
# `Story::Audit::Placing`'s header cannot drift from the code.
class Story::Audit::PlacingTest < ActiveSupport::TestCase
  Placing = Story::Audit::Placing
  LABELS = YAML.load_file(Rails.root.join("test/fixtures/files/placing_labels.yml"), symbolize_names: true)
  SETS = %w[realization-pace-after realization-pace-branches-after].freeze

  test "every phrase the grammar reads in the baseline rooms has a hand label, and no label is left unread" do
    read = baseline_detections.tally
    labelled = LABELS[:baseline].map { |row| [ row[:room], row[:kind].to_s, row[:phrase] ] }.tally

    assert_equal labelled.sort, read.sort
  end

  test "the baseline counts written in the header are the labels' counts" do
    rows = LABELS[:baseline]
    placements = rows.reject { |row| %w[noun way].include?(row[:kind].to_s) }
    nouns = rows.select { |row| row[:kind].to_s == "noun" }

    assert_equal 134, baseline_rows.size
    assert_equal [ 147, 7 ], [ placements.size, placements.count { |row| !row[:label] } ]
    assert_equal [ 21, 6 ], [ nouns.size, nouns.count { |row| !row[:label] } ]
    assert_equal 31, rows.count { |row| row[:kind].to_s == "way" }
    assert_equal [ 0, 78 ], [ rows.count { |row| row[:kind].to_s == "wall" && !row[:label] }, rows.count { |row| row[:kind].to_s == "wall" } ]
    assert_equal 19, LABELS[:misses].size
  end

  test "every phrase the grammar reads in the seed worlds' rooms has a hand label" do
    read = seed_detections.tally
    labelled = LABELS[:seed].map { |row| [ row[:world].to_s, row[:room], row[:kind].to_s, row[:phrase] ] }.tally

    assert_equal labelled.sort, read.sort
    assert_equal [ 14, 5 ], [ LABELS[:seed].size, LABELS[:seed].count { |row| !row[:label] } ]
  end

  # Each sentence below is one a model or a seed author wrote.
  test "a thing against a named wall, in a corner, by the door and in the middle" do
    assert_equal [ [ :wall, "west" ] ], kinds("A sturdy desk sits against the west wall, its surface cluttered.", items: [ "desk" ])
    assert_equal [ [ :corner, nil ] ], kinds("A cast-iron stove squats in the corner, its trivet cold.", items: [ "stove" ])
    assert_equal [ [ :door, [ 1, [] ] ] ], kinds("A worn bag hangs from hooks by the door.", items: [ "hooks" ])
    assert_equal [ [ :middle, nil ] ], kinds("The statue of a long-dead Sovereign looms at the center, its marble face serene.", items: [ "statue" ])
  end

  test "a neighbour is named by a word of a record's name" do
    assert_equal [ [ :named, [ "board", 2 ] ] ], kinds("A cart sits abandoned near the notice board, its tarpaulin flapping.", items: [ "cart", "notice board" ])
  end

  test "a phrase that places nothing is not read" do
    assert_empty kinds("A desk stands with no chair beside it, and the room has no lamp by the wall.", items: [ "desk" ])
    assert_empty kinds("The middle of the table is scarred.", items: [ "table" ])
    assert_empty kinds("Light pools over the desk and the window.", items: [ "desk" ])
  end

  test "a furniture word no record holds is an unrecorded noun, and a stair is a way when the room has one" do
    assert_equal [ "lamp" ], Placing.read(description: "A single oil lamp flickers on the desk.", room_name: "The Vestry Hulk",
                                           items: [ { name: "desk", floor: true, placed: true } ]).unrecorded.map(&:noun)

    found = Placing.read(description: "The stair to the upper floor rises at the far end.", room_name: "Room 1", ways: true)
    assert_equal [ "stair" ], found.ways.map(&:noun)
    assert_empty found.unrecorded
  end

  private

  def kinds(text, items:)
    records = items.map { |name| { name: name, description: nil, floor: true, placed: true } }
    claims = Placing.read(description: text, room_name: "The Custom House room 1", items: records).claims
    claims.values.flatten.map { |claim| [ claim.kind, claim.detail ] }
  end

  def baseline_rows
    @baseline_rows ||= begin
      seen = Set.new
      SETS.flat_map { |set| stored(set) }.select { |row| seen.add?(row.dig("answers", "detail", "description")) }
    end
  end

  def stored(set)
    data = JSON.parse(Zlib::GzipReader.open(Rails.root.join("db/eval/#{set}/readings.json.gz")) { |file| file.read })
    found = []
    walk = lambda do |node|
      case node
      when Hash
        node.dig("answers", "detail", "description") ? found << node : node.each_value(&walk)
      when Array then node.each(&walk)
      end
    end
    walk.call(data)
    found
  end

  def baseline_detections
    baseline_rows.flat_map do |row|
      detail = row["answers"]["detail"]
      items = Array(detail["items"]).map { |i| { name: i["name"], description: i["description"], floor: true, placed: false } }
      row.dig("after", "items").to_a.each { |name| items << { name: name, description: nil, floor: true, placed: false } if items.none? { |i| i[:name] == name } }
      people = Array(detail["people"]).map { |p| { name: p["fullname"], nickname: p["nickname"], appearance: p["appearance"], backstory: p["backstory"], personality: p["personality"], placed: false } }
      stairs = row.dig("facts", "plan").is_a?(Hash) && Array(row.dig("facts", "plan", "stairs")).any?
      found = Placing.read(description: detail["description"], room_name: row.dig("facts", "room").to_s, items: items, people: people, ways: stairs)
      room = Digest::SHA1.hexdigest(detail["description"])[0, 12]
      found.claims.values.flatten.map { |claim| [ room, claim.kind.to_s, claim.phrase ] } +
        found.unrecorded.map { |noun| [ room, "noun", noun.noun ] } + found.ways.map { |noun| [ room, "way", noun.noun ] }
    end
  end

  def seed_detections
    Dir[Rails.root.join("db/seeds/worlds/*.yml")].sort.flat_map do |path|
      document = WorldSeed.parse(File.read(path))
      cast = document["characters"] || []
      (document["locations"] || []).filter_map do |location|
        next if location["description"].to_s.strip.empty?

        items = Array(location["items"]).map { |i| { name: i["name"], description: i["description"], floor: true, placed: i.key?("x") } }
        people = cast.select { |c| c["location"] == location["name"] }.map do |c|
          { name: c["fullname"] || c["name"], nickname: c["nickname"], appearance: c["appearance"], backstory: c["backstory"], personality: c["personality"], placed: c.key?("x") }
        end
        found = Placing.read(description: location["description"], room_name: location["name"], items: items, people: people)
        base = [ File.basename(path), location["name"] ]
        found.claims.values.flatten.map { |claim| base + [ claim.kind.to_s, claim.phrase ] } + found.unrecorded.map { |noun| base + [ "noun", noun.noun ] } +
          found.ways.map { |noun| base + [ "way", noun.noun ] }
      end.flatten(1)
    end
  end
end
