# RECORDS -> A REN'PY PROJECT FOLDER. A story's opening, or a playthrough's
# `scene_chain`, written as `game/script.rpy`: one Ren'Py `scene` per `Scene`
# row, its people standing where `Renpy::Placement` puts them, and its prose one
# sentence per click. `Renpy::Build` turns the folder into a web build.
#
# A LINE IS NARRATION UNLESS A RECORD SAYS WHO SAID IT. The words a character
# speaks are woven into the narrator's paragraph (`Scene#description`), and what
# says whose they are is `Interaction#spoken_line`, the line the character's own
# answer carried, filed by the engine under that character. `Renpy::Speech`
# finds those words in the paragraph and the script shows them as that
# character's line. A scene with no such record -- every scene written before
# lines were recorded, and any quotation nobody recorded -- is narration, never
# a guess from quotation marks, which would be depending on the narrator's
# wording. The engine decides who is on screen.
#
# EVERY IMAGE NAME COMES FROM A RECORD ID -- `bg l<location id>`,
# `c<character id> neutral`, `side c<protagonist id>` -- never from a name,
# because Ren'Py builds image names from file names and names hold apostrophes
# and capitals. Each image is defined in the script as one of Ren'Py's built-in
# placeholders, so a scene plays before any picture of it exists; a picture,
# when one exists, replaces the definition and nothing else.
#
# A STORED PICTURE WINS. Where `Artwork.current` has a picture of the place or
# the person on this machine's disk (`rake art:generate`), the definition names
# that file instead -- the cut-out of a person when there is one -- and
# `#write!` copies it into the project as `game/art/a<artwork id>[-cut].<ext>`.
# The file is named by its row, so a retake changes the script and with it the
# build's digest. A standing person who has a second expression kept gets it
# defined too (`c<id> stern`), ready for a scene that shows it.
#
# THE PROTAGONIST IS NOT IN THE ROOM. The prose says "you", so their face sits
# beside the text box as the narrator's side image and nobody stands for them.
#
# The script is a pure function of the records (and of which kept pictures are
# on disk): the same rows export the same bytes, which is what makes `#digest`
# a build name and the stored expected script in test/fixtures/files/renpy/ a
# test.
module Renpy
  class Export
    # The text box Ren'Py's generated interface draws, at the 1920x1080 size
    # `Renpy::Build` generates it at. The side image is cropped to the head and
    # shoulders of the placeholder and fitted to this height.
    SIDE_IMAGE_HEIGHT = 270

    # A kept picture of a standing person is shown at the interface's full
    # height, feet at the bottom edge as Ren'Py's positions place them.
    STANDING_HEIGHT = Renpy::Build::HEIGHT

    # The folder under game/ that kept pictures are copied into.
    ART = "art".freeze

    attr_reader :story, :scenes, :name

    # THE STORY'S OPENING: the one arrival every playthrough of it starts on.
    def self.opening(story)
      scene = story.opening_scene or raise ArgumentError, "#{story.title.inspect} has no opening scene to export"
      new(story: story, scenes: [ scene ], name: "story-#{story.id}")
    end

    # ONE GAME'S TURNS IN ORDER, as the play page lists them.
    def self.playthrough(playthrough)
      new(story: playthrough.story, scenes: playthrough.scene_chain, name: "playthrough-#{playthrough.id}")
    end

    # `name` names the project folder and is Ren'Py's `build.name`, which must
    # be plain ASCII; the story's title is the game's display name instead.
    def initialize(story:, scenes:, name:)
      raise ArgumentError, "there is no scene to export" if scenes.empty?

      @story = story
      @scenes = scenes
      @name = name
    end

    def protagonist = @protagonist ||= story.protagonist

    def script
      [ header, definitions, body ].join("\n")
    end

    # A SHORT CONTENT DIGEST of the script, so a rebuilt scene gets a new
    # folder: a service worker's scope is its own folder, and a browser never
    # mixes an old cached build with new files.
    def digest = Digest::SHA256.hexdigest(script)[0, 10]

    # The folder a build of this export is served from under `Renpy.root`.
    def build_name = "#{name}-#{digest}"

    # Writes `<dir>/game/script.rpy`, and the kept pictures it names under
    # `<dir>/game/art/`, and returns the script's path. Only those are ours:
    # whatever else is in the folder (Ren'Py's generated interface, its cache)
    # is left for `Renpy::Build` to make or reuse.
    def write!(dir = Renpy.projects.join(name))
      game = Pathname(dir).join("game")
      FileUtils.mkdir_p(game)
      path = game.join("script.rpy")
      File.write(path, script)

      FileUtils.rm_rf(game.join(ART))
      art.each do |inside, source|
        FileUtils.mkdir_p(game.join(inside).dirname)
        FileUtils.cp(source, game.join(inside))
      end
      path
    end

    # Every place the scenes are in, in id order.
    def locations = scenes.map(&:location).uniq.sort_by(&:id)

    # Everybody who stands on screen in any of the scenes, in id order.
    def standing = scenes.flat_map { |scene| placement(scene).keys }.uniq.sort_by(&:id)

    # The story clock of the first scene the export shows in `location`.
    def first_moment_in(location)
      scenes.find { |scene| scene.location_id == location.id }&.story_timestamp || story.start_time
    end

    # { "art/a<id>.<ext>" => the kept file } for every picture the script names.
    def art
      script
      @art
    end

    private

    def header
      <<~RPY
        # Written by the text adventure from #{Renpy::Text.comment(story.title)}, #{source}.
        # Re-export rather than edit: `bin/rails renpy:export` overwrites this file.

        init 1 python:
            config.name = "#{Renpy::Text.say(story.title)}"
      RPY
    end

    def source
      name.start_with?("playthrough-") ? "#{name.tr("-", " ")}, #{scenes.size} scenes" : "its opening scene"
    end

    # Every image the body shows, defined once, in id order.
    def definitions
      @art = {}
      lines = []
      lines << %(define narrator = Character(None, image="#{protagonist_tag}")) if protagonist
      lines << side_image if protagonist
      speakers.each { |character| lines << %(define s#{character.id} = Character("#{Renpy::Text.say(character.fullname)}")) }
      locations.each do |location|
        kept = picture(location, "background")
        lines << "image bg l#{location.id} = #{kept ? %("#{kept}") : %[Placeholder("bg")]}"
      end
      standing.each do |character|
        kept = picture(character, "standing")
        shown = kept ? fitted(kept, STANDING_HEIGHT) : %[Placeholder("#{base(character)}", text="#{Renpy::Text.say(character.fullname)}")]
        lines << "image c#{character.id} #{Artwork::NEUTRAL} = #{shown}"
        (Artwork::EXPRESSIONS - [ Artwork::NEUTRAL ]).each do |expression|
          other = picture(character, "standing", expression)
          lines << "image c#{character.id} #{expression} = #{fitted(other, STANDING_HEIGHT)}" if other
        end
      end
      lines.join("\n") + "\n"
    end

    def side_image
      kept = picture(protagonist, "side")
      return "image side #{protagonist_tag} = #{fitted(kept, SIDE_IMAGE_HEIGHT)}" if kept

      placeholder = %[Placeholder("#{base(protagonist)}", text="#{Renpy::Text.say(protagonist.fullname)}")]
      "image side #{protagonist_tag} = Transform(#{placeholder}, " \
        "crop=(0.0, 0.0, 1.0, 0.6), crop_relative=True, ysize=#{SIDE_IMAGE_HEIGHT}, fit=\"contain\")"
    end

    # The kept picture of `subject` as `kind`, as the path the script names it
    # by inside game/, noted in `@art` for `#write!` to copy. Nil when there is
    # none on this machine.
    def picture(subject, kind, expression = Artwork::NEUTRAL)
      artwork = Artwork.current(subject, kind, expression) or return
      shown = artwork.shown_path
      inside = "#{ART}/a#{artwork.id}#{"-cut" if shown == artwork.cutout_path}#{shown.extname}"
      @art[inside] = shown
      inside
    end

    def fitted(inside, height) = %[Transform("#{inside}", ysize=#{height}, fit="contain")]

    def body
      lines = [ "label start:" ]
      scenes.each do |scene|
        lines << "    scene bg l#{scene.location_id}"
        placement(scene).each { |character, at| lines << "    show c#{character.id} neutral at #{at}" }
        lines.concat(clicks(scene))
      end
      lines << "    return"
      lines.join("\n") + "\n"
    end

    # The scene's paragraph, one click per sentence, a recorded line as its
    # speaker's.
    def clicks(scene)
      Renpy::Speech.pieces(scene.description, spoken(scene)).flat_map do |piece|
        if piece.speaker
          [ %(    s#{piece.speaker.id} "#{Renpy::Text.say(piece.text)}") ]
        else
          Renpy::Text.sentences(piece.text).map { |sentence| %(    "#{Renpy::Text.say(sentence)}") }
        end
      end
    end

    # { speaker => the words they said } for the scene's recorded lines.
    def spoken(scene)
      scene.interactions.select { |row| row.spoken_line.present? }.to_h { |row| [ row.character, row.spoken_line ] }
    end

    # Everybody with a recorded line in any of the scenes that the script can
    # show saying it, in id order.
    def speakers
      @speakers ||= scenes.flat_map do |scene|
        found = Renpy::Speech.pieces(scene.description, spoken(scene)).filter_map(&:speaker)
        found.uniq
      end.uniq.sort_by(&:id)
    end

    def placement(scene) = (@placements ||= {})[scene.id] ||= Renpy::Placement.new(scene, protagonist: protagonist).positions

    def protagonist_tag = "c#{protagonist.id}"

    # Ren'Py's placeholder people come as a man and a woman; anyone else gets
    # the one Ren'Py itself falls back to. A placeholder says nothing about a
    # person beyond its label, which carries their name.
    def base(character) = character.male? ? "boy" : "girl"
  end
end
