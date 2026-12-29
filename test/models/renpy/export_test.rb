require "test_helper"

class Renpy::ExportTest < ActiveSupport::TestCase
  include TemporaryArtRoot

  EXPECTED = Rails.root.join("test/fixtures/files/renpy/the-lunar-cartographer-opening.rpy")

  # The checked-in world's opening, exported. Image names are record ids, and a
  # test database hands out different ids from a freshly seeded one, so the
  # stored script names the room `l1`, Isbet `c1` and Grenn `c2` and the
  # comparison maps this run's ids onto those.
  def lunar_cartographer
    WorldSeed::Loader.load_file(Rails.root.join("db/seeds/worlds/the-lunar-cartographer.yml"))
  end

  def with_stored_ids(script, story)
    ids = {
      "l#{story.opening_scene.location_id}" => "l1",
      "c#{story.protagonist.id}" => "c1",
      "c#{story.characters.find_by!(fullname: "Grenn Ollivar").id}" => "c2"
    }
    script.gsub(/\b[lc]\d+\b/) { |name| ids.fetch(name, name) }
  end

  test "the Lunar Cartographer's opening exports to the stored script" do
    story = lunar_cartographer
    script = Renpy::Export.opening(story).script

    assert_equal EXPECTED.read, with_stored_ids(script, story)
  end

  test "the opening is six clicks, every word of the paragraph on one of them" do
    story = lunar_cartographer
    said = Renpy::Export.opening(story).script.scan(/^    "(.*)"$/).flatten

    assert_equal 6, said.size
    assert_equal story.opening_scene.description.squish, said.join(" ")
  end

  test "the protagonist is the narrator's side image and nobody stands for them" do
    story = lunar_cartographer
    script = Renpy::Export.opening(story).script
    isbet = story.protagonist

    assert_includes script, %(define narrator = Character(None, image="c#{isbet.id}"))
    assert_includes script, "image side c#{isbet.id} = "
    assert_no_match(/^    show c#{isbet.id}\b/, script)
  end

  test "an exported project is a game folder holding the script" do
    story = lunar_cartographer
    export = Renpy::Export.opening(story)

    Dir.mktmpdir do |dir|
      path = export.write!(dir)

      assert_equal Pathname(dir).join("game/script.rpy"), path
      assert_equal export.script, path.read
    end
  end

  test "the build name is the export's name and a digest of its script" do
    story = lunar_cartographer
    export = Renpy::Export.opening(story)

    assert_match(/\Astory-#{story.id}-\h{10}\z/, export.build_name)
    before = export.build_name
    assert_equal before, Renpy::Export.opening(story).build_name, "the same rows export the same bytes"

    story.opening_scene.update!(description: "Something else happens. Then it stops.")
    assert_not_equal before, Renpy::Export.opening(story.reload).build_name
  end

  test "a playthrough exports its own turns, one Ren'Py scene each, in order" do
    story = lunar_cartographer
    opening = story.opening_scene
    lane = create(:location, story: story)
    turn = create(:scene, story: story, location: lane, previous_scene: opening,
                          description: "You step out. The lane is silver.")
    playthrough = create(:playthrough, story: story, character: story.protagonist,
                                       current_location: lane, current_scene: turn)

    script = Renpy::Export.playthrough(playthrough).script

    assert_operator script.index("scene bg l#{opening.location_id}"), :<, script.index("scene bg l#{lane.id}")
    assert_includes script, "image bg l#{lane.id} = Placeholder(\"bg\")"
    assert_match(/scene bg l#{lane.id}\n    "You step out\."\n    "The lane is silver\."\n    return\n\z/, script)
    assert_equal "playthrough-#{playthrough.id}", Renpy::Export.playthrough(playthrough).name
  end

  test "a stored picture replaces its placeholder, the cut-out of a person, and is copied into the project" do
    story = lunar_cartographer
    room = story.opening_scene.location
    grenn = story.characters.find_by!(fullname: "Grenn Ollivar")
    isbet = story.protagonist
    placeholders = Renpy::Export.opening(story).build_name
    background = create(:artwork, subject: room, file: "room.jpg")
    portrait = create(:artwork, :standing, subject: grenn)
    side = create(:artwork, :side, subject: isbet)
    stern = create(:artwork, :standing, subject: grenn, expression: "stern", source: portrait,
                                        file: "character/stern.png", cutout_file: "character/stern-cut.png")
    [ background, portrait, side, stern ].each do |artwork|
      [ artwork.file, artwork.cutout_file ].compact.each { |file| keep_picture(file) }
    end
    export = Renpy::Export.opening(story)
    script = export.script

    assert_includes script, %(image bg l#{room.id} = "art/a#{background.id}.jpg"\n)
    assert_includes script, %(image c#{grenn.id} neutral = Transform("art/a#{portrait.id}-cut.png", ysize=1080, fit="contain")\n)
    assert_includes script, %(image c#{grenn.id} stern = Transform("art/a#{stern.id}-cut.png", ysize=1080, fit="contain")\n)
    assert_includes script, %(image side c#{isbet.id} = Transform("art/a#{side.id}-cut.png", ysize=270, fit="contain")\n)
    assert_no_match(/Placeholder/, script)
    assert_includes script, "    show c#{grenn.id} neutral at right\n", "the body is unchanged: only definitions name pictures"
    assert_not_equal placeholders, export.build_name

    Dir.mktmpdir do |dir|
      export.write!(dir)
      game = Pathname(dir).join("game")
      assert_equal portrait.cutout_path.binread, game.join("art/a#{portrait.id}-cut.png").binread
      assert_equal background.path.binread, game.join("art/a#{background.id}.jpg").binread
      assert_equal 4, game.join("art").children.size
    end

    first_take = export.build_name
    create(:artwork, subject: room, file: "retake.jpg")
    keep_picture("retake.jpg")
    assert_not_equal first_take, Renpy::Export.opening(story).build_name, "a retake is a new build"
  end

  test "a picture recorded but not on this machine leaves the placeholder" do
    story = lunar_cartographer
    create(:artwork, subject: story.opening_scene.location, file: "made-elsewhere.png")

    assert_equal EXPECTED.read, with_stored_ids(Renpy::Export.opening(story).script, story)
    assert_empty Renpy::Export.opening(story).art
  end

  test "a story with no opening scene says so" do
    story = create(:story)

    assert_raises(ArgumentError) { Renpy::Export.opening(story) }
  end

  test "text from records cannot open a substitution, a tag or the string" do
    story = create(:story, title: 'The [Odd] {b}"Quoted"\ Story')
    room = create(:location, story: story)
    hero = create(:character, story: story, is_protagonist: true, sex: "female", fullname: "Ada [the] {i}Bold")
    guest = create(:character, story: story, sex: "male", fullname: 'Bram "Brick" O\'Neil')
    scene = create(:scene, :opening, story: story, location: room,
                                     description: 'He writes [name] and {w} on the wall. "Read it," he says.')
    scene.characters = [ hero, guest ]

    script = Renpy::Export.opening(story.reload).script

    assert_includes script, %(config.name = "The [[Odd] {{b}\\"Quoted\\"\\\\ Story")
    assert_includes script, %(text="Ada [[the] {{i}Bold")
    assert_includes script, %(text="Bram \\"Brick\\" O'Neil")
    assert_includes script, %(    "He writes [[name] and {{w} on the wall.")
    assert_includes script, %(    "\\"Read it,\\" he says.")
  end

  test "a recorded spoken line is shown as its speaker's, and the rest of the paragraph is narration" do
    story = create(:story)
    room = create(:location, story: story)
    create(:character, story: story, is_protagonist: true, sex: "female")
    wren = create(:character, story: story, sex: "female", fullname: "Wren Halloway")
    scene = create(:scene, :opening, story: story, location: room, description: %(Wren turns to you. "Huh?" she says. She shuts her eyes.))
    scene.characters = [ wren ]
    create(:interaction, character: wren, scene: scene, location: room, spoken_line: "Huh?")

    script = Renpy::Export.opening(story.reload).script

    assert_includes script, %(define s#{wren.id} = Character("Wren Halloway"))
    assert_includes script, %(    "Wren turns to you."\n    s#{wren.id} "Huh?"\n    "she says."\n    "She shuts her eyes."\n)
  end

  # `renpy.sh lint --error-code` on what the exporter writes, when this machine
  # has the SDK (TA_RENPY_SDK; docs/local-deploy.md). Ren'Py is the judge of
  # whether the script parses and every image it shows is defined. Lint does NOT
  # read say text, so an unescaped `[`, `{` or `"` passes it: the escaping test
  # above is what guards those, not this one.
  test "Ren'Py's own lint passes the exports" do
    sdk = Renpy.sdk
    skip "no Ren'Py SDK here (set TA_RENPY_SDK to lint the export)" unless sdk&.join("renpy.sh")&.executable?

    story = create(:story, title: 'The [Odd] {b}"Quoted"\ Story')
    room = create(:location, story: story)
    hero = create(:character, story: story, is_protagonist: true, sex: "female", fullname: "Ada [the] {i}Bold")
    scene = create(:scene, :opening, story: story, location: room, description: 'He writes [name] and {w}. "Go," he says.')
    scene.characters = [ hero ]

    [ Renpy::Export.opening(lunar_cartographer), Renpy::Export.opening(story.reload) ].each do |export|
      Dir.mktmpdir do |dir|
        export.write!(dir)
        assert Renpy::Build.new(export, sdk: sdk, io: nil).lint(dir), "renpy.sh lint --error-code failed on #{export.name}"
      end
    end
  end
end
