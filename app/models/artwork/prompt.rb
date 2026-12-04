# THE TEXT AN IMAGE MODEL READS, and the only text it reads. Bria's cut-out
# reads none; Seedream reads exactly what these return.
#
# THESE ARE APPROVED WORDING. The fixed sentences below were approved verbatim,
# and test/models/artwork/prompt_test.rb holds the three prompts they make for
# The Lunar Cartographer's opening, byte for byte, in
# test/fixtures/files/art/. A changed word here fails that test on purpose: a
# prompt is not changed without a baseline (AGENTS.md), and the stored prompt,
# seed and picture beside every `Artwork` row are what a re-run at the same
# seed is compared against.
#
# GAME TEXT GOES IN VERBATIM: the story's genre, a person's age, sex, people
# (their race and its description), appearance and worn things, and a place's
# whole description, exactly as the records hold them. Nothing here shortens,
# rewrites or summarises them -- a model doing that would be a step nobody can
# check.
#
# A PLACE'S NAME IS LEFT OUT on purpose: it often holds a person's name, and a
# model handed a name tends to paint it as lettering.
#
# A line whose record is blank is left out rather than sent half-empty. The
# approved prompts have every line; the rule only matters for a sparser world.
class Artwork
  module Prompt
    STYLE = "Style: a painted fantasy illustration, oil-painting look with visible brushwork, muted colours, " \
            "soft natural light. No text, no lettering, no readable signs, no signature, no watermark, no border.".freeze

    STANDING = "A character portrait for a visual novel: one person, standing, shown from the knees up, body turned " \
               "slightly toward the viewer, a calm neutral expression, arms relaxed or holding what the description " \
               "says this person carries. A plain, flat, light-grey background with nothing else in the picture and " \
               "no shadow on the ground.".freeze

    SIDE = "A character portrait for a visual novel: one person, head and shoulders, turned slightly toward the " \
           "viewer, a calm neutral expression. A plain, flat, light-grey background with nothing else in the " \
           "picture.".freeze

    BACKGROUND = "A painted background for a visual novel, showing one place from a standing person's eye level in " \
                 "a wide view. The place is empty: no people, no figures, no hands, no animals. Show only the place " \
                 "itself, its furniture and objects, and whatever can be seen through its windows.".freeze

    PLACE_HEADING = "The place, as the story describes it to the player. It is written to \"you\"; paint the place, " \
                    "not the person standing in it:".freeze

    # When a person has nothing worn on record.
    ORDINARY_CLOTHES = "ordinary clothes that suit the story's world.".freeze

    # The second-expression edit, sent with the first portrait as its reference.
    EXPRESSION = "Keep this exact person: the same face, hair, body, clothes, pose, framing, plain light-grey " \
                 "background and painting style as in the reference image. Change only the facial expression, " \
                 "to: %s.".freeze

    # The story clock's hour -> the part of the day a background is painted at.
    PARTS_OF_DAY = [
      [ 5..7, "dawn" ], [ 8..11, "morning" ], [ 12..16, "afternoon" ], [ 17..19, "evening" ]
    ].freeze
    NIGHT = "night".freeze

    module_function

    # A person standing in the scene, shown from the knees up.
    def standing(character) = person(STANDING, character)

    # The protagonist's head and shoulders, beside the text box.
    def side(character) = person(SIDE, character)

    # A place, empty, at the time of day `at` (the scene's story clock).
    def background(location, at:)
      context = [ genre(location.story), "Time of day: #{time_of_day(at)}." ].compact.join("\n")
      [ BACKGROUND, context, "#{PLACE_HEADING}\n#{location.description}", STYLE ].join("\n\n")
    end

    # A second expression of a portrait. `expression` is one of
    # `Artwork::EXPRESSIONS`, never game text.
    def expression(expression) = format(EXPRESSION, expression)

    # "night (11 p.m.)"
    def time_of_day(at)
      at = at.utc
      part = PARTS_OF_DAY.find { |hours, _| hours.cover?(at.hour) }&.last || NIGHT
      hour = at.hour % 12
      hour = 12 if hour.zero?
      clock = at.min.zero? ? hour.to_s : format("%d:%02d", hour, at.min)
      "#{part} (#{clock} #{at.hour < 12 ? "a.m." : "p.m."})"
    end

    def person(frame, character)
      about = [
        genre(character.story),
        [ ("Age: #{character.age}." if character.age), ("Sex: #{character.sex_label}." if character.sex.present?) ].compact.join(" ").presence,
        people(character.race),
        ("How this person looks: #{character.appearance}" if character.appearance.present?),
        "What this person is wearing: #{wearing(character)}"
      ].compact.join("\n")
      [ frame, about, STYLE ].join("\n\n")
    end

    def genre(story) = ("Genre of the story: #{story.genre}." if story.genre.present?)

    def people(race)
      return if race.nil?

      [ "This person's people: #{race.name}.", race.description.presence ].compact.join(" ")
    end

    # Each worn thing the world gives this person, "name: description", in id
    # order; the world layer, because a portrait belongs to the world.
    def wearing(character)
      worn = Item.templates.where(character: character, worn: true).order(:id)
      return ORDINARY_CLOTHES if worn.empty?

      worn.map { |item| [ item.name, item.description.presence ].compact.join(": ") }.join(" ")
    end
  end
end
