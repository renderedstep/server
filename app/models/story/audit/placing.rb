# WHERE THE WORDS PUT A THING OR A PERSON IN A ROOM, READ OUT OF PROSE, AND
# WHICH FURNITURE THE WORDS NAME AT ALL. Beside `Story::Audit::Prose`'s
# `size_claims` and `storey_claims`, and for the same reason: what this returns
# is what a passage CLAIMED, and the passage alone convicts nobody.
# `Eval::Realization::Scorer#judge_placed_off_its_words` compares a claim with
# the cells the game held, and `#judge_named_with_no_record` compares a noun
# with the records. This file holds no cell and no verdict.
#
# A PORT OF TA-94'S PLACING-PHRASE READER (`audit.py` in that task's evidence,
# read with the same lexicon, the same negations and the same subject rules),
# with the geometry moved to `Eval::Realization::Layout` and the judging to the
# scorer. TA-94 ran it over the generated rooms in the two baseline sets and
# over the seed worlds; the hand labels of those detections are the rows of
# `test/fixtures/files/placing_labels.yml`, and `Story::Audit::PlacingTest`
# reads them back against this grammar, so the counts below cannot drift from
# the code unseen.
#
# WHAT IT READS, AND ONLY THIS. A relation word followed by a determiner and a
# run of words, whose head noun is one the grammar knows:
#
#   corner   "in the corner", "in the north-east corner"
#   wall     "against the wall", "against the east wall", "along the far wall"
#   door     "by the door", "beside the doorway", "near the entrance"; and
#            "the corner by the door", judged together (`Layout#composite`)
#   middle   "in the middle of the room"; "the middle of the table" is a
#            complement and is not read
#   named    "beside the stove", "under the window" -- another fixture or
#            person, by a word of its name
#   noun     furniture the words name that NO record holds, read from "by the
#            rack" where no record has a rack, and from every mention of a
#            furniture word the room's own name does not carry
#
# THE SUBJECT IS WHOEVER THE SENTENCE IS ABOUT, and that is the part that is
# wrong sometimes. A thing's own first sentence, and any that opens with It or
# Its, place that thing. In the room's words, the nearest mention before the
# phrase is the subject, and a phrase opening a sentence takes the first
# mention after it that is not the phrase's own object. A person's appearance
# places them when a posture word comes first. The role-noun clause ("the
# ringer stands by the door") names a person through their own sheet and only
# when exactly one person fits.
#
# MEASURED BY HAND, and every count here is asserted by `PlacingTest` against the
# labels. Detections are what the grammar read; a false positive is a detection
# that is not a placing phrase read with the right subject, kind and object.
#
#   134 generated readings, the two baseline sets (`realization-pace-after`,
#   `realization-pace-branches-after`), read in full:
#     147 placing claims  140 right, 7 wrong   wall 78/78, door 28/28, middle 3/3,
#                                              far wall 3/3, corner 1/1, beside a
#                                              thing 18/23, unrecorded neighbour
#                                              9/10, window 0/1
#      21 nouns no record holds   15 right, 6 wrong
#      31 stair-like words        all right (a way, not a fixture)
#   The 7 wrong claims: a gaze ("squinting at the lamp's light"), a verb read as
#   a noun ("stands" as the candle stand), a last noun taken for the subject
#   ("his back against the boulder" given to the log he sits on), and the verb
#   "holds" read into the phrase ("by the stair holds a timetable", twice).
#   The 6 wrong nouns: five parts of a recorded thing (a fountain's basin three
#   times, a gutter's grate, a lamp post's lantern) and the city's braziers,
#   which are not in the room.
#
#   The 6 rooms of the seed worlds that carry words (`db/seeds/worlds`), 14
#   detections: the 1 claim is right; of 13 nouns 8 are furniture no record holds
#   and 5 are not (a stair and a hatch that are ways out, a boat hook that is
#   carried, a shelf of rock, desks in the office beyond a doorway).
#
# WHAT IT MISSES, by the same reading: 19 placing phrases of the shapes it reads
# ("line the south wall", "stove occupies the corner", "hooks along the opposite
# wall") in the baseline sets and 38 whose object is a pronoun ("a filing cabinet
# squats beside it") -- about seven in ten of the placing phrases in those rooms
# are read. The seed rooms are hand-written and nearly every placing phrase in
# them is one of these misses (4 noted). THE BASELINE SAMPLE IS NARROW: six in
# ten of its claims come from one room sort (The Custom House room 1), written
# in the same few sentences, so the precision above is that of a repetitive
# corpus and the first set bought with layouts is the first measurement of how
# often the check FIRES.
#
# THE NOUN READING STAYS HERE AND IS NOT A CHECK. 11 of 34 is too many wrong to
# report as a rate -- `Eval::Realization::UNAVAILABLE_TO_A_REALIZATION`'s
# `named_with_no_record` carries the count. The claims are a check
# (`Eval::Realization::Scorer#judge_placed_off_its_words`), one the scorer
# reports apart from the headline and labels a keyword check.
module Story::Audit::Placing
  extend self

  # A claim: its kind (:corner :wall :farwall :door :middle :named
  # :unrecorded :window), the detail the kind carries, the phrase as written,
  # the sentence it stood in and whose words it came from.
  Claim = Data.define(:kind, :detail, :phrase, :sentence, :source)

  # A furniture noun the words name. `placed_by` is the phrases that placed it.
  Noun = Data.define(:noun, :sentence, :placed_by)

  # What one room's words came to. `claims` is keyed by [:item, index] or
  # [:person, index] into the lists the reader was handed; `unrecorded` and
  # `ways` are the nouns with no record.
  Read = Data.define(:claims, :unrecorded, :ways)

  FURNITURE = %w[
    window windowsill sill ladder hatch trapdoor stair stairs staircase stairway steps stairwell
    fireplace hearth chimney mantel mantelpiece counter shelf shelves table bench bed cot bunk
    chest cupboard dresser desk chair stool stove oven range lamp lantern candle candles rug carpet curtain
    archway arch alcove niche pillar beam rafter rafters well pump altar basin sink tub barrel
    cask crate sack peg hook hooks rack cabinet wardrobe bookcase bookshelf loom anvil forge kiln press
    cradle screen partition balcony pew lectern stall trough coffer safe clock mirror painting portrait
    tapestry statue fountain brazier grate cauldron bucket pail workbench dais throne post railing rail
    mattress pallet hammock settle armchair sofa couch trestle easel globe chandelier bellows vat tank cage
  ].to_set.freeze
  CLIMBS = %w[ladder hatch trapdoor stair stairs staircase stairway steps stairwell].to_set.freeze
  WINDOWS = %w[window windows windowsill sill].to_set.freeze
  COMPASS = %w[north south east west].freeze

  NEG = /\b(no|without|nor|not a|not one|never a|instead of)\s+(?:[\w'-]+\s+){0,2}$/
  REL = "(next to|in front of|at the foot of|at the head of|on either side of|across from|close to|up against|" \
        "beside|alongside|by|at|near|against|above|over|under|underneath|beneath|below|behind|flanking|" \
        "opposite|facing|in|into|on|onto|to|along|inside|from|between)"
  DET = "(the|a|an|one|its|his|her|their|your|[A-Z][\\w-]*'s)"
  # The lookahead captures the next one to four words without consuming them,
  # so two phrases that share a word are both found.
  PHRASE = /\b#{REL}\s+#{DET}(?=((?:\s+[\w'-]+){1,4}))/i

  STOP = %w[of by with and to in on at where that which who as for from near beside under above over behind
            into onto or but so is are was were goes go stands sits lies hangs looks opens has had can while
            when until against along below beneath across between facing opposite inside through up down off out].to_set.freeze
  HEADS = %w[corner wall door doorway entrance threshold window windowsill sill middle centre center].to_set.freeze
  ROOMISH = %w[room floor yard court hall chamber kitchen space square shop office cellar loft attic cell corridor
               hallway passage barn stable workshop store storeroom nave church chapel tavern inn parlour parlor
               study library ward vault crypt cave clearing street lane market green plaza courtyard garden dock
               quay deck platform landing stair tower house building camp tent hut mill forge smithy bakery pantry
               scullery bedroom dormitory gallery hold cabin ring circle field meadow glade grove road path bridge
               gate gatehouse guardroom lodge lobby foyer vestibule sanctuary temple shrine arena pit].to_set.freeze
  PLACING = %w[set kept propped pushed tucked leaning leant lying hung hanging built bolted fixed nailed standing
               placed stacked piled wedged mounted driven sunk fitted resting left pinned stood just right close up
               and].to_set.freeze
  PASSIVE_OK = %w[kept set left placed stood propped stacked piled hung tucked leaning standing lying sitting
                  waiting seated stands sits lies hangs leans waits is are was stand sit lie hang].to_set.freeze
  ADJACENT = { "next to" => 1, "beside" => 1, "alongside" => 1, "by" => 1, "at" => 1, "against" => 1,
               "up against" => 1, "at the foot of" => 1, "at the head of" => 1, "on either side of" => 1,
               "flanking" => 1, "above" => 1, "over" => 1, "under" => 1, "underneath" => 1, "beneath" => 1,
               "below" => 1, "behind" => 1, "in front of" => 1, "near" => 2, "close to" => 2, "between" => 1 }.freeze
  GAZE = /\b(look|looks|looked|looking|stare|stares|staring|glance|glances|gaze|gazes|peer|peers|point|points|pointing|nod|nods|smile|smiles|frown|frowns|wave|waves|shout|shouts|aim|aims|throw|throws)\b[^.;:]*$/i
  LIGHT = /\b(cast|casts|casting|throws|throwing|spills|spilling|pools|pooling|light|glow|shadow|shadows|shine|shines|shining)\b[^.;,]*$/i
  POSTURE = /\b(stand|stands|standing|sit|sits|sitting|seated|lean|leans|leaning|wait|waits|waiting|kneel|kneels|kneeling|perched|crouched|hunched|lounging|slumped|propped|works|working|behind)\b/i
  AMBIG = %w[loom cradle painting well press post rail screen safe stall grate arch column sack range bench].to_set.freeze
  DETS = %w[a an the one two three its his her their each every this that some old small low single narrow wide great
            iron wooden stone].to_set.freeze
  MODIFIED = %w[oil light lights glow post posts shade black wick smoke fittings drawer drawers top leg legs sill frame
                frames pane panes glass shutters shutter ledge seat back cloth lid key keys handle hinge hinges
                brackets bracket rope ropes chain flame flames lit stub wax bolt].to_set.freeze
  ROLE = %w[mother father son daughter brother sister wife husband aunt uncle grandmother grandfather ringer clerk
            guard keeper porter warden justicar inspector sub-inspector landlord landlady priest].to_set.freeze
  FURN_MENTION = (FURNITURE - %w[steps beam settle range].to_set).freeze

  # A word reduced to the form the lexicon holds: possessive and plural off.
  def lemma(word)
    w = word.to_s.downcase.tr("’", "'").delete_prefix("'").delete_suffix("'")
    w = w.delete_suffix("'s")
    return "shelf" if w == "shelves"
    return { "benches" => "bench", "boxes" => "box", "bellows" => "bellows", "stairs" => "stair" }.fetch(w, w.chop) \
      if %w[steps stairs rafters candles hooks doors windows benches boxes bellows].include?(w)
    return "#{w[0..-4]}y" if w.end_with?("ies") && w.length > 4
    return w[0..-3] if w.end_with?("ches", "shes", "xes")
    return w.chomp("s") if w.end_with?("s") && !w.end_with?("ss") && w.length > 3

    w
  end

  def words(text) = text.to_s.scan(/[A-Za-z][A-Za-z'’-]*/).map { |w| lemma(w) }

  # The words a record's name answers to, for a reader to recognise it by.
  def name_words(name)
    name.to_s.scan(/[A-Za-z][A-Za-z'’-]*/).flat_map { |w| w.split("-").map { |part| lemma(part) } }.to_set -
      %w[the a an of and].to_set
  end

  def norm(text) = text.to_s.tr("’", "'").gsub("—", " -- ").tr("–", "-")

  def sentences(text) = norm(text).split(/(?<=[.!?])\s+|\n+/).map(&:strip).reject(&:empty?)

  # THE PHRASE AS WRITTEN, up to its head noun.
  def shown(match, known)
    out = []
    match[3].split.each do |token|
      break if STOP.include?(token.downcase)

      out << token
    end
    at = out.each_index.select { |k| known_word?(lemma(out[k]), known) }.last
    out = at ? out[0..at] : out.first(1)
    "#{match[0]} #{out.join(" ")}".strip
  end

  def known_word?(word, known) = HEADS.include?(word) || FURNITURE.include?(word) || known.include?(word)

  # THE HEAD NOUN OF A RUN OF WORDS: the last known noun before a stop word,
  # so a compound ends at its last known noun ("the lamp rack", "the stove door").
  def head_of(tokens, known)
    run = []
    tokens.each do |token|
      break if STOP.include?(token.downcase)

      run << token
    end
    at = run.each_index.select { |k| known_word?(lemma(run[k]), known) }.last
    return [ nil, run.map { |t| lemma(t) } ] if at.nil?

    [ lemma(run[at]), run[0...at].map { |t| lemma(t) } ]
  end

  # A RELATION PHRASE -> [kind, detail], or nil when it places nothing read.
  # `known` is the set of words some record's name answers to; a `:named`
  # claim carries the word and the reach in paces, and the scorer finds the
  # record.
  def classify(match, room_name, known, person: false)
    rel = match[1].downcase
    det = match[2]
    head, mods = head_of(match[3].split, known)
    return nil if head.nil?

    before = match.pre_match
    return nil if NEG.match?("#{before[-30..] || before} ")
    return nil if rel == "by" && !%w[the your his her their].include?(det.downcase) && !det.end_with?("'s")

    if rel == "by"
      prev = before[-25..].to_s.scan(/[\w'-]+/).last
      return nil if prev && prev.downcase.end_with?("ed", "en") && !PASSIVE_OK.include?(prev.downcase)
    end
    raw = match[3].split
    return nil if rel == "at" && GAZE.match?(before)
    return nil if %w[over across on].include?(rel) && LIGHT.match?(before)
    return nil if head == "corner" && raw.any? { |t| t.downcase.start_with?("corners") }

    if %w[middle centre center].include?(head)
      tail = match.post_match
      keep = tail.match(/\A\s+(?:[\w'-]+\s+){0,2}?(?:middle|centre|center)\s+of\s+(?:the|this|a|its|his|her)\s+([\w'-]+)/)
      return nil if keep && !(ROOMISH | name_words(room_name)).include?(lemma(keep[1]))
    end
    rel = "at" if person && %w[on in].include?(rel) && (known.include?(head) || FURNITURE.include?(head)) && !HEADS.include?(head)

    if head == "corner" && %w[in into at inside to].include?(rel)
      comp = mods.find { |w| w.match?(/\A(?:(?:north|south)-?(?:east|west)?|(?:north|south)(?:east|west))\z/) }
      return [ :corner, comp ]
    end
    if head == "wall" && [ "against", "up against", "on", "in", "into", "to", "along", "from", "by" ].include?(rel)
      comp = mods.find { |w| COMPASS.include?(w) }
      return [ :wall, comp ] if comp
      return [ :farwall, nil ] if mods.any? { |w| %w[far back rear end].include?(w) }

      return [ :wall, nil ]
    end
    if %w[door doorway entrance threshold].include?(head) && (ADJACENT.key?(rel) || %w[inside in].include?(rel))
      return nil if rel == "in" && head != "doorway"
      return nil if det.downcase == "its" || (det.end_with?("'s") && det.downcase != "your")
      return nil if mods.any? { |w| known.include?(w) }
      return nil if mods.any? { |w| %w[trap cupboard oven cell cabinet wardrobe stove].include?(w) }

      return [ :door, [ %w[near close\ to].include?(rel) ? 2 : 1, mods ] ]
    end
    return [ :window, %w[near close\ to].include?(rel) ? 2 : 1 ] if %w[window windowsill sill].include?(head) && ADJACENT.key?(rel)
    return [ :middle, nil ] if %w[middle centre center].include?(head) && %w[in at].include?(rel)

    if ADJACENT.key?(rel)
      return [ :named, [ head, ADJACENT[rel] ] ] if known.include?(head)
      return [ :unrecorded, head ] if FURNITURE.include?(head) && %w[the a an one].include?(det.downcase)
    end
    nil
  end

  def claims_in(text, room_name, known)
    text.to_enum(:scan, PHRASE).filter_map do
      match = Regexp.last_match
      kind = classify(match, room_name, known)
      [ kind, shown(match, known) ] if kind
    end
  end

  # THE MENTIONS IN A SENTENCE: [start, end, subject] where a subject is a
  # record key ([:item, i] or [:person, j]) or [:furniture, noun] for a furniture
  # word no record carries.
  def mentions(sentence, refs, room_words)
    out = []
    sentence.to_enum(:scan, /[A-Za-z][A-Za-z'-]*/).each do
      m = Regexp.last_match
      w = lemma(m[0])
      before = sentence[0...m.begin(0)]
      prev = before[-40..].to_s.scan(/[\w'-]+/)
      next if before[-30..].to_s.match?(/\bof\s+(?:the\s+|a\s+)?(?:[\w'-]+\s+)?\z/) && prev.any? && prev.last.downcase != "middle"

      if refs.key?(w)
        out << [ m.begin(0), m.end(0), refs[w].first ]
        next
      end
      next unless FURN_MENTION.include?(w) && !room_words.include?(w)
      next if AMBIG.include?(w) && !(prev.any? && (DETS.include?(prev.last.downcase) || prev.last.end_with?("'s")))
      next if NEG.match?("#{before[-30..]} ") || before[-5..].to_s.match?(/\bno\s+\z/)

      nxt = sentence[m.end(0)..].match(/\A\s+([\w'-]+)/)
      next if nxt && MODIFIED.include?(nxt[1].downcase)
      next if sentence[m.end(0), 2] == "'s"

      out << [ m.begin(0), m.end(0), [ :furniture, w ] ]
    end
    out
  end

  # THE WHOLE ROOM. `items` is [{name:, description:, floor:, placed:}],
  # `people` [{name:, nickname:, appearance:, backstory:, personality:,
  # placed:}], `ways` whether the room has a way up or down on record (a
  # stair noun is then a way out and not a missing fixture).
  def read(description:, room_name:, items: [], people: [], ways: false)
    refs = Hash.new { |h, k| h[k] = [] }
    items.each_with_index { |item, i| name_words(item[:name]).each { |w| refs[w] << [ :item, i ] } }
    people.each_with_index do |person, j|
      (name_words(person[:name]) | name_words(person[:nickname])).each { |w| refs[w] << [ :person, j ] }
    end
    refs.default_proc = nil
    known = refs.keys.to_set
    room_words = name_words(room_name)
    record = ->(key) { key[0] == :item ? items[key[1]] : people[key[1]] }
    placed = ->(key) { record.call(key)[:placed] }
    # Candidates for a word, other than the subject; a placed one is preferred.
    reach = lambda do |subject|
      known.select { |w| refs[w].any? { |key| key != subject } }.to_set
    end
    claims = Hash.new { |h, k| h[k] = [] }
    placed_unrecorded = Hash.new { |h, k| h[k] = [] }
    refs.each_value { |list| list.sort_by! { |key| placed.call(key) ? 0 : 1 } }

    # A thing's own words: the first sentence, and any opening It or Its.
    items.each_with_index do |item, i|
      next unless item[:floor]

      sents = sentences(item[:description])
      mine = sents.each_with_index.select { |s, k| k.zero? || s.match?(/\A(It|Its)\b/) }.map(&:first)
      clauses = []
      mine.each do |s|
        parts = s.split(/,\s*|\s+--\s+|;\s*/)
        clauses << parts.first
        parts.drop(1).each do |part|
          first = part.scan(/[\w'-]+/).first.to_s.downcase
          clauses << part if first.match?(/\A#{REL[1..-2]}\z/) || PLACING.include?(first)
        end
      end
      clauses.compact.each do |s|
        claims_in(s, room_name, reach.call([ :item, i ])).each do |kind, phrase|
          next if kind[0] == :named && !reach.call([ :item, i ]).include?(kind[1][0])

          claims[[ :item, i ]] << Claim.new(kind[0], kind[1], phrase, s, "its own words")
        end
      end
    end

    # The room's words.
    sentences(description).each do |s|
      ms = mentions(s, refs, room_words)
      s.to_enum(:scan, PHRASE).each do
        m = Regexp.last_match
        prior = ms.select { |x| x[1] <= m.begin(0) }
        after = ms.select { |x| x[0] >= m.end(0) }
        subj = prior.last&.at(2)
        if subj.nil? && m.begin(0) < 4
          free = after.reject do |x|
            s[0...x[0]].match?(/\b(of|between|beside|by|near|under|above|behind|with|on|in|at|from|to|into|against)\s+(?:the|a|an|its|his|her|their|your)?\s*(?:[\w'-]+\s+)?\z/)
          end
          subj = free.first&.at(2)
        end
        next if subj.nil?

        me = subj[0] == :furniture ? nil : subj
        k = classify(m, room_name, me ? reach.call(me) : known, person: subj[0] == :person)
        next unless k

        if subj[0] == :furniture
          placed_unrecorded[subj[1]] << shown(m, known) if %i[corner wall farwall door middle named window unrecorded].include?(k[0])
          next
        end
        next if k[0] == :named && !reach.call(me).include?(k[1][0])

        claims[me] << Claim.new(k[0], k[1], shown(m, known), s, "the room's words")
      end
      s.scan(/\b(fills|filling|blocks|blocking|darkens|stands in|standing in|waits in|leans in)\s+the\s+(doorway|door)\b/i) do
        m = Regexp.last_match
        prior = ms.select { |x| x[1] <= m.begin(0) && x[2][0] == :person }
        claims[prior.last[2]] << Claim.new(:door, [ 1, [] ], m[0], s, "the room's words") if prior.any?
      end
      s.scan(/\b(your|the|old)\s+([A-Za-z-]+)\s+(?:is\s+)?(stands|sits|kneels|waits|leans|lies|is standing|is sitting|standing|sitting|works|bends|crouches)\s+(.{0,60})/i) do
        m = Regexp.last_match
        role = m[2].downcase
        next unless ROLE.include?(role)

        who = people.each_index.select do |j|
          [ people[j][:nickname], people[j][:appearance], people[j][:backstory], people[j][:personality] ]
            .compact.join(" ").downcase.match?(/\b#{Regexp.escape(role)}\b/)
        end
        next unless who.size == 1

        j = who.first
        claims_in(m[4], room_name, reach.call([ :person, j ])).first&.then do |kind, phrase|
          claim = Claim.new(kind[0], kind[1], phrase, s, "the room's words")
          claims[[ :person, j ]] << claim unless claims[[ :person, j ]].include?(claim)
        end
      end
    end

    # A person's own description.
    people.each_with_index do |person, j|
      sentences(person[:appearance]).each do |s|
        s.to_enum(:scan, PHRASE).each do
          m = Regexp.last_match
          next unless POSTURE.match?("#{s[0...m.begin(0)]}#{m[1]}")

          k = classify(m, room_name, reach.call([ :person, j ]), person: true)
          next if k.nil? || (k[0] == :named && !reach.call([ :person, j ]).include?(k[1][0]))

          claims[[ :person, j ]] << Claim.new(k[0], k[1], shown(m, known), s, "their own words")
        end
      end
    end

    names = items.flat_map { |item| name_words(item[:name]).to_a }.to_set
    has_window = (names & %w[window windowsill sill].to_set).any?
    seen = Set.new
    unrecorded = []
    way_nouns = []
    sentences(description).each do |s|
      mentions(s, refs, room_words).each do |_st, _en, what|
        if what[0] == :furniture
          noun = what[1]
          next if seen.include?(noun) || names.include?(noun)
          next if WINDOWS.include?(noun) && has_window

          seen << noun
          entry = Noun.new(noun, s, placed_unrecorded[noun])
          if CLIMBS.include?(noun) && ways
            way_nouns << entry
          else
            unrecorded << entry
          end
        end
      end
    end
    Read.new(claims: claims, unrecorded: unrecorded, ways: way_nouns)
  end
end
