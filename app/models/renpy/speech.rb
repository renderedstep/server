# A SCENE'S PARAGRAPH CUT INTO NARRATION AND WHAT A RECORDED SPEAKER SAID.
#
# The speaker is never read off the prose. `Interaction#spoken_line` is the
# record: the character's own answer carried the words, and the engine filed
# them under the character it was asking. This only finds where in the
# narrator's paragraph those words were kept, so the script can show them as a
# line of that character's.
#
# A quoted stretch is the speaker's when its words are part of the recorded
# line's words -- so a line the narrator split around "she says" is two
# stretches that both belong to the speaker. Any other quoted stretch, and
# everything outside quotes, stays narration: a line nobody recorded is never
# given a speaker, which is the old rule and still the default.
module Renpy
  module Speech
    module_function

    # `speaker` is the `Character` who said `text`, or nil for narration.
    Piece = Data.define(:speaker, :text)

    QUOTED = /"([^"]+)"|“([^”]+)”/

    # `lines` is { character => the words they said }.
    def pieces(paragraph, lines)
      known = lines.transform_values { |line| " #{Story::Audit::Prose.spoken_words(line)} " }
                   .reject { |_character, words| words.strip.empty? }
      paragraph.to_s.split(/\n\s*\n/).flat_map { |block| block_pieces(block, known) }
    end

    def block_pieces(block, known)
      pieces = []
      rest = 0
      block.scan(QUOTED) do
        found = Regexp.last_match
        said = found[1] || found[2]
        speaker, = known.find { |_character, words| words.include?(" #{Story::Audit::Prose.spoken_words(said)} ") }
        next if speaker.nil? || Story::Audit::Prose.spoken_words(said).empty?

        pieces << Piece.new(nil, block[rest...found.begin(0)])
        pieces << Piece.new(speaker, said)
        rest = found.end(0)
      end
      pieces << Piece.new(nil, block[rest..])
      pieces.reject { |piece| piece.speaker.nil? && Story::Audit::Prose.spoken_words(piece.text).empty? }
    end
  end
end
