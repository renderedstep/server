# WHAT THE PLAYER CALLS A PERSON, besides their fullname and nickname, and how
# a typed name reaches it.
#
# Ida Marsh calls Annis Marsh "mother", and the narration does too, so "say
# hello to your mother" has to be Annis. A world file says so with `called:
# [mother]` on the person (`WorldSeed::Loader`); nothing invents one.
#
# THE ENGINE READS THE COLUMN, so this reads it the same way. Every live turn
# resolves people in the Rust engine (renderedstep/engine#109): `turn::person_of`
# reads `characters.called` as a JSON array of strings and takes anything else
# -- null, not JSON, not an array, a number or a blank in it -- as no name. The
# coder below loads exactly that, so the Ruby reference loop, the doctor and the
# exporter never see a name the engine does not, and a malformed row reads as
# nothing rather than raising. `Story::Doctor#called_the_engine_cannot_read`
# reports such a row.
#
# THE COLUMN'S TYPE IS THE ENGINE'S TOO: `text`, nullable, no default. Anything
# else is a schema difference the engine refuses every turn over; the migration
# says so.
module Character::Called
  # WORDS TAKEN OFF THE FRONT OF A NAME before it is matched to a person, so
  # "your mother", "Ida's mother" and "the guard" each name whoever is called
  # the rest. The engine's `room::without_determiners`, word for word.
  DETERMINERS = %w[your my his her their our the a an].freeze

  # "Ida's" and "Ida’s": a word ending in a possessive, straight or curly, with
  # something in front of it.
  POSSESSIVE = /.(?:'|’)s\z/

  # The column as the engine reads it: the strings of a JSON array, none blank.
  def self.load(json)
    names = json.blank? ? [] : JSON.parse(json)
    names.is_a?(Array) ? names.select { |name| name.is_a?(String) && name.present? } : []
  rescue JSON::ParserError
    []
  end

  # No names is a null, which is what every person was before the column.
  def self.dump(names) = names.blank? ? nil : JSON.generate(names)

  # The name with each determiner or possessive in front of it taken off, as
  # long as something is left after it: "your" alone stays "your".
  def self.without_determiners(name)
    rest = name.to_s.strip
    loop do
      word, after = rest.split(/\s+/, 2)
      after = after.to_s.strip
      lower = word.to_s.downcase
      return rest if after.empty? || !(DETERMINERS.include?(lower) || lower.match?(POSSESSIVE))

      rest = after
    end
  end
end
