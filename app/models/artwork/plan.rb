# EVERY PICTURE AN EXPORT COULD SHOW, its prompt and its price, worked out
# from records and nothing else -- no call, no spend. `rake art:prompts` prints
# it; `rake art:generate` picks from it, adds up the bill and refuses a bill
# over its cap before anything is sent.
#
# THE PICTURES FOLLOW THE EXPORT (`Renpy::Export`), so a plan can never ask
# for a picture the scene does not show, nor miss one it does:
#
#   l<id>          each place the scenes are in            background, Seedream
#   c<id>          each person standing in them            standing, Seedream, cut out
#   c<id>          the protagonist, beside the text box    side, Seedream, cut out
#   c<id>-<expr>   each standing person's other expression from their portrait,
#                  Seedream's edit endpoint, cut out
#
# A key is the Ren'Py image tag the picture becomes, so `ONLY=c2` names the
# same thing the script calls `c2`. A cut-out is part of its picture's key and
# its price: it is never wanted without the picture under it.
#
# A PLACE IS PAINTED AT THE TIME OF THE FIRST SCENE THE EXPORT SHOWS THERE.
# Its background is made once and kept, like the place itself; a later scene
# at another hour shows the same picture.
class Artwork
  class Plan
    # Ren'Py's interface is 1920x1080 (`Renpy::Build`), so a background is
    # painted at exactly that size and shown without scaling.
    SIZES = {
      "background" => [ Renpy::Build::WIDTH, Renpy::Build::HEIGHT ],
      "standing" => [ 1024, 1536 ],
      "side" => [ 1024, 1024 ]
    }.freeze

    # What the plan will not do, said before anything is spent.
    class Refused < StandardError; end

    Picture = Data.define(:key, :label, :subject, :kind, :expression, :endpoint, :prompt, :width, :height, :cutout, :source_key) do
      # The list price of this picture and its cut-out.
      def price
        FalImageAgent::PRICES.fetch(endpoint) + (cutout ? FalImageAgent::PRICES.fetch(FalImageAgent::REMOVE_BACKGROUND) : 0)
      end

      # The picture already kept for this key, if any.
      def stored = Artwork.current(subject, kind, expression)
    end

    attr_reader :export

    def initialize(export)
      @export = export
    end

    def self.bill(pictures) = pictures.sum(BigDecimal("0"), &:price)

    def pictures
      @pictures ||= [
        *export.standing.map { |character| person(character, "standing") },
        *([ person(export.protagonist, "side") ] if export.protagonist),
        *paintable_locations.map { |location| background(location) },
        *export.standing.flat_map { |character| expressions(character) }
      ]
    end

    # Places with no description, which there is nothing to paint from.
    def unpaintable = export.locations.select { |location| location.description.blank? }

    # The pictures `rake art:generate` would make: those named by `only` (all
    # of them when nil), less those already kept unless `again`. Refuses an
    # unknown key, and an expression whose portrait is neither kept nor made in
    # the same run.
    def select(only: nil, again: false)
      wanted = only&.map(&:strip)&.reject(&:empty?)
      unknown = Array(wanted) - pictures.map(&:key)
      raise Refused, "No picture #{unknown.join(", ")} in this scene; `rake art:prompts` lists them." if unknown.any?

      chosen = pictures.select { |picture| wanted.nil? || wanted.include?(picture.key) }
      chosen = chosen.reject(&:stored) unless again
      chosen.each do |picture|
        next if picture.source_key.nil?

        source = pictures.find { |candidate| candidate.key == picture.source_key }
        next if chosen.include?(source) || source.stored&.path&.file?

        raise Refused, "#{picture.key} is painted from #{source.key}'s portrait, which is not made yet: " \
                       "add #{source.key} to ONLY."
      end
      chosen
    end

    private

    def paintable_locations = export.locations - unpaintable

    def person(character, kind)
      prompt = kind == "side" ? Artwork::Prompt.side(character) : Artwork::Prompt.standing(character)
      picture("c#{character.id}", character.fullname, character, kind, Artwork::NEUTRAL, FalImageAgent::TEXT_TO_IMAGE, prompt)
    end

    def background(location)
      prompt = Artwork::Prompt.background(location, at: export.first_moment_in(location))
      picture("l#{location.id}", location.name, location, "background", Artwork::NEUTRAL, FalImageAgent::TEXT_TO_IMAGE, prompt,
              cutout: false)
    end

    def expressions(character)
      (Artwork::EXPRESSIONS - [ Artwork::NEUTRAL ]).map do |expression|
        picture("c#{character.id}-#{expression}", "#{character.fullname}, #{expression}", character, "standing", expression,
                FalImageAgent::EDIT, Artwork::Prompt.expression(expression), source_key: "c#{character.id}")
      end
    end

    def picture(key, label, subject, kind, expression, endpoint, prompt, cutout: true, source_key: nil)
      width, height = SIZES.fetch(kind)
      Picture.new(key:, label:, subject:, kind:, expression:, endpoint:, prompt:, width:, height:, cutout:, source_key:)
    end
  end
end
