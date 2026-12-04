# WORDS FROM A RECORD, MADE SAFE FOR A REN'PY SCRIPT, and a paragraph cut into
# the sentences a player clicks through one at a time.
#
# Inside Ren'Py text `[` starts a substitution and `{` a text tag, so a literal
# one is written doubled; the string is double-quoted, so `"` and `\` are
# backslashed. Nothing a record holds is ever read by Ren'Py as code: prose
# reaches a script only through `.say`, and a title in a comment through
# `.comment`.
module Renpy
  module Text
    module_function

    # One line of a Ren'Py say statement or a Python string literal: escaped,
    # and on one line.
    def say(text)
      squish(text)
        .gsub("\\") { "\\\\" }
        .gsub('"') { '\\"' }
        .gsub("[", "[[")
        .gsub("{", "{{")
    end

    # A record's words in a `#` comment, which only a line break can end.
    def comment(text) = squish(text)

    # THE PARAGRAPH, ONE SENTENCE PER CLICK. A sentence ends at `.`, `!`, `?`
    # or `…`, with any closing quote or bracket kept on it, where the next word
    # starts with a capital (after any opening quote). That reads an
    # abbreviation before a name ("Mr. Holt") as two sentences; it never drops
    # or reorders a word, and every word on the page stays on some click.
    SENTENCE_END = /([.!?…]+["'”’)\]]*)\s+(?=["'“‘(\[]*[[:upper:]])/

    def sentences(paragraph)
      paragraph.to_s.split(/\n\s*\n/).flat_map do |block|
        squish(block).gsub(SENTENCE_END) { "#{$1}\n" }.split("\n")
      end.reject(&:blank?)
    end

    def squish(text) = text.to_s.gsub(/\s+/, " ").strip
  end
end
