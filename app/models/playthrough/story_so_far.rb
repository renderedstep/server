# YOUR STORY SO FAR: every line of one game a model drafted, read back first
# by place and then by person, with what the owner did to each -- writing
# mode's third page, after the paragraphs (stage 1) and the people's lines
# (stage 2) of the log.
#
# A READING OF ROWS THAT ARE ALREADY THERE, and nothing else. The lines are the
# log's own: a scene's paragraph where it holds a model's draft
# (`Playthrough::Paragraph.draft?`) and what each person said on a
# conversation turn (`Playthrough::Paragraph.replies`), each beside the
# owner's row for it, if any (`.for_scenes`, `.lines`). Which turns are this
# game's is `Playthrough#turn_log`, the walk the log itself renders, so this
# page and the log cannot disagree about what the story holds. Nothing here
# writes: acting on a line from the page goes through the same controller, the
# same session method and the same engine writer as acting on it in the log.
#
# FIRST BY PLACE: a scene's place is the room it was set in (`Scene#location`),
# and places come in the order the game first reached them, so a place
# revisited later gathers every line set there, in the order they were
# played. THEN BY PERSON: inside a place, the narrator's paragraphs first and
# then each person who spoke there, in the order they first did.
#
# ONLY DRAFTS: a place where the owner has made no line their own -- every
# line in it still the model's draft. That is all this says about gaps; it
# does not find them.
class Playthrough::StorySoFar
  # ONE LINE A MODEL WROTE. `reply` is the person's `Interaction` for a line of
  # what they said, and nil for the scene's own paragraph; `row` is the owner's
  # `Playthrough::Paragraph` for it, nil while it is still a draft.
  Line = Data.define(:scene, :reply, :row) do
    # The words as the model wrote them, which the scene and the interaction
    # keep whatever the owner does.
    def draft = reply ? reply.action : scene.description

    # Whether the owner has made this line theirs: kept, edited or rewritten.
    def owned? = row.present? && row.revised?

    # The words the page shows as the line: the owner's, or the draft.
    def text = owned? ? row.text : draft

    # What the owner did, in the engine's word, or nil for a draft.
    def revision = (row.revision if owned?)
  end

  # ONE VOICE IN ONE PLACE: `character` nil is the narrator's paragraphs.
  Voice = Data.define(:character, :lines) do
    def narrator? = character.nil?
  end

  # ONE PLACE AND EVERY LINE SET THERE, by voice.
  Place = Data.define(:location, :voices) do
    # A room named in the place it is in, as the play page names it: "the
    # taproom of The Rusted Anchor".
    def name = [ location.name, location.containing_place&.name ].compact.join(" of ")

    def lines = voices.flat_map(&:lines)

    def only_drafts? = lines.none?(&:owned?)
  end

  def initialize(playthrough)
    @playthrough = playthrough
  end

  # The game's places that hold a line, in the order the game first reached
  # them, each with its lines by voice.
  def places
    @places ||= lines.group_by { |line| line.scene.location }.map do |location, set_here|
      # `partition` rather than `sort_by`, which is not stable: the people
      # keep the order they first spoke in.
      narrator, people = set_here.group_by { |line| line.reply&.character }.partition { |character, _| character.nil? }
      voices = (narrator + people).map { |character, spoken| Voice.new(character: character, lines: spoken) }
      Place.new(location: location, voices: voices)
    end
  end

  # The places where every line is still a model's draft.
  def only_drafts = places.select(&:only_drafts?)

  # Every line the game holds, in the order it was played: on each turn, what
  # each person said, then the paragraph around it -- the log's own order.
  def lines
    @lines ||= begin
      paragraphs = @playthrough.paragraphs.for_scenes.index_by(&:scene_id)
      said = @playthrough.paragraphs.lines.index_by { |row| [ row.scene_id, row.character_id ] }
      turns.flat_map do |scene|
        replies = Playthrough::Paragraph.replies(scene).map do |reply|
          Line.new(scene: scene, reply: reply, row: said[[ scene.id, reply.character_id ]])
        end
        paragraph = (Line.new(scene: scene, reply: nil, row: paragraphs[scene.id]) if Playthrough::Paragraph.draft?(scene))
        [ *replies, *paragraph ]
      end
    end
  end

  private

  # The log's turns, with the places they were set in and those places' own
  # place, which the page names a room by.
  def turns
    @playthrough.turn_log.tap do |scenes|
      ActiveRecord::Associations::Preloader.new(records: scenes, associations: { location: :parent_location }).call
    end
  end
end
