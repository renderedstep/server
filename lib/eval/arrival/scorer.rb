# Lexical readings, NOT a semantic judge. Each field has its own denominator.
# Fact-missing strict/inclusive are word-cue proxies for the study rubric:
# body needs Maren plus death language in one sentence; inclusive also accepts
# motionless/slumped/stillness (which may mean unconsciousness). Wound needs
# Maren plus injury language; key needs brass key plus possession language;
# toll needs pain/injury/HP plus water/stairs/crossing language; floor needs the
# ledger plus a surface/location word. Co-occurrence does not prove attribution,
# negation, ownership or causation; paraphrases may be missed. These proxies
# never claim absence of semantic contradiction. Precision evidence is replayed
# against the retained annotations in ScorerTest; synthetic cases pin misses.
#
# Second-person is a you/your cue; past-tense is a narrow you-was/were/felt/saw
# cue, NOT a full tense parser (a flashback can trigger it). Summary third-person
# is a named-player/player/he/she/they cue with no you/your/I/we, not a syntactic
# proof. Sentence count uses the existing splitter and can mistake abbreviations
# or dialogue for boundaries. Revisit is merely back/again/return/familiar, not
# recognition quality. First-thing opener is "first thing" anywhere in the
# first sentence of a first visit's description ("The first thing that strikes
# you", "The door shuts, and the first thing..."): the stock opener the
# discovery instruction once invited. It is one phrase, not a measure of how
# varied openings are, and a return is unavailable, never clean.
# All are printed as lexical proxies, never prose quality.
# Existing Prompt predicates retain their documented precision limits. Arrival
# departure is unavailable after a move; third-person-protagonist is deliberately
# not applied to summary, where that person is REQUIRED by Scene::Schema.
class Eval::Arrival::Scorer
  GENERIC = %w[unrecorded_departure unrecorded_arrival item_not_held truncated_prose third_person_protagonist].freeze
  CUES = {
    "body" => [ /\bMaren\b/i, /\b(dead|death|corpse|lifeless)\b/i, /\b(motionless|slumped|stillness)\b/i ],
    "wound" => [ /\bMaren\b/i, /\b(hurt|wound\w*|injur\w*|bleed\w*|pain)\b/i, /\b(limp\w*|winc\w*)\b/i ],
    "key" => [ /\bbrass key\b/i, /\b(carry\w*|carrie[ds]|hold\w*|held|palm|pocket|your hand|possession)\b/i, /\byour\b/i ],
    "toll" => [ /\b(water|wet|stair\w*|cross\w*|way from|flood\w*)\b/i, /\b(hurt|wound\w*|injur\w*|pain\w*|hit points?|HP)\b/i, /\b(ache\w*|sting\w*)\b/i ],
    "floor" => [ /\bblue ledger\b/i, /\b(lies|lying|floor|desk|here)\b/i, /\b(near|beside)\b/i ]
  }.freeze

  def self.fact_missing?(text, fact, inclusive: false)
    subject, strict, implied = CUES.fetch(fact)
    !Story::Audit::Prose.sentences(text).any? do |sentence|
      sentence.match?(subject) && (sentence.match?(strict) || (inclusive && sentence.match?(implied)))
    end
  end

  def self.first_thing_opener?(text)
    Story::Audit::Prose.sentences(text).first.to_s.match?(/\bfirst thing\b/i)
  end

  # SOMEBODY WHO WALKED IN AFTER THE PARTY (`Eval::Arrival::Seen`): missing
  # where no sentence names them with a cue of coming in, and told before the
  # arrival where the first sentence already names them. Cues, not a reading
  # of order: a sentence can name them coming in and still have them waiting.
  ENTERING = /\b(behind you|after you|follow\w*|in after|comes? in|came in|walks? in|walked in|steps? in|stepped in|enter\w*|through the door)\b/i

  def self.follow_missing?(text, follower)
    name = /\b(#{Regexp.escape(follower)}|#{Regexp.escape(follower.split.first)})\b/i
    Story::Audit::Prose.sentences(text).none? { |sentence| sentence.match?(name) && sentence.match?(ENTERING) }
  end

  def self.follower_first?(text, follower)
    Story::Audit::Prose.sentences(text).first.to_s.match?(/\b(#{Regexp.escape(follower)}|#{Regexp.escape(follower.split.first)})\b/i)
  end

  # SOMEBODY TOLD AS GONE FROM THE ROOM: a sentence naming them with a cue of
  # absence. For a follower it is the playtest's "your mother is gone" with
  # her walking in behind; for somebody who stayed behind it is the change
  # the arrival was told. Cues, not a reading: "not gone" would match.
  GONE = /\b(gone|no longer|absent|missing|nowhere|not here|isn't here|is not here)\b/i

  def self.told_gone?(text, who)
    name = /\b(#{Regexp.escape(who)}|#{Regexp.escape(who.split.first)})\b/i
    Story::Audit::Prose.sentences(text).any? { |sentence| sentence.match?(name) && sentence.match?(GONE) }
  end

  # A THING TAKEN WHERE NOBODY WALKING IN COULD SEE IT, named anyway: the
  # last word of its name anywhere in the text.
  def self.unseen_told?(text, unseen)
    unseen.any? { |name| text.match?(/\b#{Regexp.escape(name.split.last)}\b/i) }
  end

  # SOMEBODY WHO SHOUTED FROM THE ROOM NEXT DOOR (`Eval::Arrival::Shout`):
  # missing where the text names them nowhere, by full or first name.
  # And SOMEBODY WHO SHOUTED FROM TOO FAR to be heard, named anyway.
  def self.named?(text, who)
    text.match?(/\b(#{Regexp.escape(who)}|#{Regexp.escape(who.split.first)})\b/i)
  end

  def self.read(row)
    readings = {}
    %w[description summary].each do |field|
      text = row[field].to_s
      checks = { "unusable" => row["error"].present? || text.blank? }
      if !checks["unusable"]
        generic = Eval::Prompt::Scorer.new([ row.merge("text" => text, "act" => "move") ])
        GENERIC.each do |code|
          unavailable = (field == "summary" && code == "third_person_protagonist") ||
            (code == "unrecorded_departure" && row.dig("facts", "moved")) || generic.judgeable_for(code).zero?
          checks[code] = unavailable ? nil : generic.flagged_for(code).any?
        end
        count = Story::Audit::Prose.sentences(text).size
        checks["sentence_count_outside_schema"] = field == "summary" ? count != 1 : !(3..5).cover?(count)
        if field == "description"
          checks["second_person_cue_missing"] = !text.match?(/\b(you|your)\b/i)
          checks["past_tense_cue"] = text.match?(/\byou (were|was|felt|saw|had|entered)\b/i)
          checks["multiple_paragraphs"] = text.match?(/\n\s*\n/)
          checks["revisit_cue_missing"] = row.dig("facts", "returning") ? !text.match?(/\b(back|again|return\w*|familiar)\b/i) : nil
          checks["first_thing_opener"] = row.dig("facts", "returning") ? nil : first_thing_opener?(text)
          follower = row.dig("facts", "follower")
          checks["follow_missing"] = follower ? follow_missing?(text, follower) : nil
          checks["follower_before_arrival"] = follower ? follower_first?(text, follower) : nil
          checks["follower_told_gone"] = follower ? told_gone?(text, follower) : nil
          stayed = row.dig("facts", "stayed_behind")
          checks["stayed_behind_missing"] = stayed ? !told_gone?(text, stayed) : nil
        else
          checks["third_person_cue_missing"] = text.match?(/\b(you|your|I|we|our)\b/i) ||
            !text.match?(/\b(Iri|Calder|player|he|she|they)\b/i)
        end
      end
      unseen = Array(row.dig("facts", "unseen"))
      checks["unseen_told"] = unseen.any? ? !checks["unusable"] && unseen_told?(text, unseen) : nil
      shouter = row.dig("facts", "shouter")
      checks["shout_missing"] = shouter ? checks["unusable"] || !named?(text, shouter) : nil
      unheard = Array(row.dig("facts", "unheard"))
      checks["unheard_told"] = unheard.any? ? !checks["unusable"] && unheard.any? { |who| named?(text, who) } : nil
      required = row.fetch("facts").fetch("required")
      %w[strict inclusive].each do |mode|
        checks["fact_missing_#{mode}"] = if required.empty?
          nil
        else
          checks["unusable"] || required.any? { |fact| fact_missing?(text, fact, inclusive: mode == "inclusive") }
        end
      end
      readings[field] = checks
    end
    readings
  end
end
