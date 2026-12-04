# WHO STANDS WHERE in one scene, decided from records and nothing else.
#
# Who: the scene's cast (`characters_scenes`) minus the protagonist, who is the
# narrator's side image rather than somebody in the room -- plus, on a turn
# where the player talked to somebody (`resolved_action` `talk`, `acted_on` a
# Character), that person.
#
# Where, using Ren'Py's three standard positions:
#
#   - the person spoken to stands at `center`;
#   - everybody else, in id order, takes the first free place of
#     `FILL_ORDER`: right, then left, then centre.
#
# MORE PEOPLE THAN PLACES: the person spoken to always stands, then the others
# by id until the three places are full; the rest are not drawn. The prose still
# says they are there -- every line is narration -- so leaving one off the
# screen loses a picture and never a word.
module Renpy
  class Placement
    FILL_ORDER = %w[right left center].freeze

    def initialize(scene, protagonist:)
      @scene = scene
      @protagonist = protagonist
    end

    # { Character => "right" | "left" | "center" }, in the order to `show` them.
    def positions
      free = FILL_ORDER.dup
      placed = {}

      if addressed
        placed[addressed] = "center"
        free.delete("center")
      end

      (cast - [ addressed ]).each do |character|
        break if free.empty?

        placed[character] = free.shift
      end

      placed
    end

    # The person the player talked to on this turn, if that is what it was.
    def addressed
      return @addressed if defined?(@addressed)

      record = @scene.acted_on_record
      @addressed = (record if @scene.recorded_action == "talk" && record.is_a?(Character) && record != @protagonist)
    end

    private

    def cast
      (@scene.characters.to_a + [ addressed ]).compact.uniq.reject { |character| character == @protagonist }.sort_by(&:id)
    end
  end
end
