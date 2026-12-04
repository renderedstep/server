# RECORDS -> A REN'PY PROJECT FOLDER. A story's opening, or a playthrough's
# `scene_chain`, written as `game/script.rpy`: one Ren'Py `scene` per `Scene`
# row, its people standing where `Renpy::Placement` puts them, and its prose one
# sentence per click. `Renpy::Build` turns the folder into a web build.
#
# EVERY LINE IS NARRATION, and that is the rule this file exists to keep. The
# words a character speaks are woven into the narrator's paragraph
# (`Scene#description`); no record says who said which line, so giving a line
# to a speaker would mean guessing from quotation marks, which is depending on
# the narrator's wording. The engine decides only who is on screen. Do not
# split speech out of the prose.
#
# EVERY IMAGE NAME COMES FROM A RECORD ID -- `bg l<location id>`,
# `c<character id> neutral`, `side c<protagonist id>` -- never from a name,
# because Ren'Py builds image names from file names and names hold apostrophes
# and capitals. Each image is defined in the script as one of Ren'Py's built-in
# placeholders, so a scene plays before any picture of it exists; a picture,
# when one exists, replaces the definition and nothing else.
#
# THE PROTAGONIST IS NOT IN THE ROOM. The prose says "you", so their face sits
# beside the text box as the narrator's side image and nobody stands for them.
#
# The script is a pure function of the records: the same rows export the same
# bytes, which is what makes `#digest` a build name and the stored expected
# script in test/fixtures/files/renpy/ a test.
module Renpy
  class Export
    # The text box Ren'Py's generated interface draws, at the 1920x1080 size
    # `Renpy::Build` generates it at. The side image is cropped to the head and
    # shoulders of the placeholder and fitted to this height.
    SIDE_IMAGE_HEIGHT = 270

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

    # Writes `<dir>/game/script.rpy` and returns its path. Only the script is
    # ours: whatever else is in the folder (Ren'Py's generated interface, its
    # cache) is left for `Renpy::Build` to make or reuse.
    def write!(dir = Renpy.projects.join(name))
      game = Pathname(dir).join("game")
      FileUtils.mkdir_p(game)
      path = game.join("script.rpy")
      File.write(path, script)
      path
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
      lines = []
      lines << %(define narrator = Character(None, image="#{protagonist_tag}")) if protagonist
      lines << side_image if protagonist
      locations.each { |location| lines << %(image bg l#{location.id} = Placeholder("bg")) }
      standing.each do |character|
        lines << %(image c#{character.id} neutral = Placeholder("#{base(character)}", text="#{Renpy::Text.say(character.fullname)}"))
      end
      lines.join("\n") + "\n"
    end

    def side_image
      placeholder = %[Placeholder("#{base(protagonist)}", text="#{Renpy::Text.say(protagonist.fullname)}")]
      "image side #{protagonist_tag} = Transform(#{placeholder}, " \
        "crop=(0.0, 0.0, 1.0, 0.6), crop_relative=True, ysize=#{SIDE_IMAGE_HEIGHT}, fit=\"contain\")"
    end

    def body
      lines = [ "label start:" ]
      scenes.each do |scene|
        lines << "    scene bg l#{scene.location_id}"
        placement(scene).each { |character, at| lines << "    show c#{character.id} neutral at #{at}" }
        Renpy::Text.sentences(scene.description).each { |sentence| lines << %(    "#{Renpy::Text.say(sentence)}") }
      end
      lines << "    return"
      lines.join("\n") + "\n"
    end

    def placement(scene) = (@placements ||= {})[scene.id] ||= Renpy::Placement.new(scene, protagonist: protagonist).positions

    def protagonist_tag = "c#{protagonist.id}"

    def locations = scenes.map(&:location).uniq.sort_by(&:id)

    def standing = scenes.flat_map { |scene| placement(scene).keys }.uniq.sort_by(&:id)

    # Ren'Py's placeholder people come as a man and a woman; anyone else gets
    # the one Ren'Py itself falls back to. A placeholder says nothing about a
    # person beyond its label, which carries their name.
    def base(character) = character.male? ? "boy" : "girl"
  end
end
