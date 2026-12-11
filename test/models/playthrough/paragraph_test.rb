require "test_helper"

# The player's paragraph, in a game they narrate: prose kept beside the turn,
# one per author per scene, and a check's finding read back as notes. Who
# writes the row and when it is checked are the engine's and the session's,
# and `Playthrough::PlayerNarratesTest` holds those.
class Playthrough::ParagraphTest < ActiveSupport::TestCase
  test "a paragraph is valid with a game, a turn and some words" do
    assert_predicate build(:playthrough_paragraph), :valid?
  end

  test "a paragraph with no words is not one" do
    paragraph = build(:playthrough_paragraph, text: "  ")

    assert_not_predicate paragraph, :valid?
    assert_includes paragraph.errors[:text], "can't be blank"
  end

  test "only the player writes one today" do
    paragraph = build(:playthrough_paragraph, author: "narrator")

    assert_not_predicate paragraph, :valid?
    assert_includes paragraph.errors[:author], "is not included in the list"
  end

  test "a turn has one paragraph per author" do
    kept = create(:playthrough_paragraph)
    second = build(:playthrough_paragraph, playthrough: kept.playthrough, scene: kept.scene)

    assert_not_predicate second, :valid?
    assert_raises(ActiveRecord::RecordNotUnique) { second.save!(validate: false) }
  end

  test "an unchecked paragraph has no notes, and a checked one says what was found" do
    assert_nil build(:playthrough_paragraph).notes
    assert_not_predicate build(:playthrough_paragraph), :checked?
    assert_equal [], build(:playthrough_paragraph, :checked).notes

    note = build(:playthrough_paragraph, :flagged).notes.sole
    assert_equal "truncated_prose", note.code
    assert_equal "the narration the player read stops mid-sentence", note.headline
    assert_equal "…and then the", note.evidence
  end

  test "whose it is is the game's player" do
    player = create(:player)
    paragraph = create(:playthrough_paragraph, playthrough: create(:playthrough, player: player, mode: "player_narrates"))

    assert_equal player, paragraph.player
  end

  test "it goes with its game and with its turn" do
    paragraph = create(:playthrough_paragraph)
    assert_difference -> { Playthrough::Paragraph.count }, -1 do
      paragraph.scene.destroy!
    end

    other = create(:playthrough_paragraph)
    assert_difference -> { Playthrough::Paragraph.count }, -1 do
      other.playthrough.destroy!
    end
  end

  test "a paragraph is kept for its game alone unless something says otherwise" do
    assert_equal "none", create(:playthrough_paragraph).consent
    assert_predicate build(:playthrough_paragraph, consent: "owner"), :valid?

    paragraph = build(:playthrough_paragraph, consent: "everyone")
    assert_not_predicate paragraph, :valid?
    assert_includes paragraph.errors[:consent], "is not included in the list"
  end

  test "the owner's consent goes only to a game nobody was invited to" do
    assert_equal "owner", Playthrough::Paragraph.consent_for(build(:playthrough))
    assert_equal "none", Playthrough::Paragraph.consent_for(build(:playthrough, player: build(:player)))
  end

  # ELIGIBLE ASKS BOTH THE WORD AND THE GAME, so a row that says `owner` in an
  # invited player's game -- however it came to say so -- is never in a set.
  test "only the owner's own paragraphs, beside a request, are eligible for a set" do
    owners = create(:playthrough_paragraph, :captured)
    kept_for_the_game = create(:playthrough_paragraph, :captured, consent: "none")
    no_request = create(:playthrough_paragraph, :captured, requests: nil)
    invited = create(:playthrough_paragraph, :captured,
                     playthrough: create(:playthrough, player: create(:player), mode: "player_narrates"))

    assert_equal [ owners ], Playthrough::Paragraph.eligible.to_a
    assert_predicate owners, :eligible?
    [ kept_for_the_game, no_request, invited ].each { |paragraph| assert_not_predicate paragraph, :eligible? }
  end

  # A KEPT DRAFT IS A MODEL'S WORDS, so it is never in a set of the owner's
  # prose -- while a paragraph the player narrated (no revision) and the
  # owner's edit and rewrite still are. `where.not(revision: "kept")` would
  # have dropped the first of those in SQL.
  test "a kept draft is never eligible, and the owner's own words still are" do
    narrated = create(:playthrough_paragraph, :captured)
    edited = create(:playthrough_paragraph, :captured, :revised, revision: "edited")
    rewritten = create(:playthrough_paragraph, :captured, :revised, revision: "rewritten")
    kept = create(:playthrough_paragraph, :captured, :revised, revision: "kept")

    assert_equal [ narrated, edited, rewritten ], Playthrough::Paragraph.eligible.order(:id).to_a
    [ narrated, edited, rewritten ].each { |paragraph| assert_predicate paragraph, :eligible? }
    assert_not_predicate kept, :eligible?
  end

  test "a revision is one of the three, or none for a paragraph the player narrated" do
    Playthrough::Paragraph::REVISIONS.each { |revision| assert_predicate build(:playthrough_paragraph, :revised, revision: revision), :valid? }
    assert_not_predicate build(:playthrough_paragraph), :revised?
    assert_predicate build(:playthrough_paragraph, :revised), :revised?

    paragraph = build(:playthrough_paragraph, revision: "polished")
    assert_not_predicate paragraph, :valid?
    assert_includes paragraph.errors[:revision], "is not included in the list"
  end

  # AN OPENING SCENE IS SHARED BY EVERY GAME OF ITS STORY, so each game keeps
  # its own row for it, and one game's row is never another's.
  test "two games keep their own paragraphs for one shared scene, and one game one" do
    first = create(:playthrough_paragraph, :revised)
    other = create(:playthrough, story: first.playthrough.story)
    second = build(:playthrough_paragraph, :revised, playthrough: other, scene: first.scene)
    assert_predicate second, :valid?
    second.save!

    assert_equal [ first ], first.playthrough.paragraphs.for_scenes.to_a
    again = build(:playthrough_paragraph, :revised, playthrough: other, scene: first.scene)
    assert_not_predicate again, :valid?
    assert_raises(ActiveRecord::RecordNotUnique) { again.save!(validate: false) }
  end

  test "a person's line sits beside the scene's paragraph and is not one of the scene's" do
    paragraph = create(:playthrough_paragraph, :revised)
    line = create(:playthrough_paragraph, :revised, playthrough: paragraph.playthrough, scene: paragraph.scene,
                                                    character: create(:character, story: paragraph.playthrough.story))

    assert_equal [ paragraph ], paragraph.playthrough.paragraphs.for_scenes.to_a
    assert_equal [ line ], paragraph.playthrough.paragraphs.lines.to_a
    assert_equal [ paragraph, line ].sort_by(&:id), paragraph.playthrough.paragraphs.order(:id).to_a
  end

  # A PERSON'S LINE ANSWERS A PERSON'S REQUEST, never a narrator's, so it is
  # never in a set of the owner's paragraphs -- even with a request on the row,
  # which the engine never writes beside one.
  test "a person's line is never eligible, however it was revised" do
    paragraph = create(:playthrough_paragraph, :captured, :revised, revision: "rewritten")
    lines = %w[kept edited rewritten].map do |revision|
      create(:playthrough_paragraph, :captured, :revised, revision: revision, playthrough: paragraph.playthrough,
                                                          scene: paragraph.scene,
                                                          character: create(:character, story: paragraph.playthrough.story))
    end

    assert_equal [ paragraph ], Playthrough::Paragraph.eligible.to_a
    lines.each { |line| assert_not_predicate line, :eligible? }
  end

  # THE RUBY READING OF THE ENGINE'S `narrates::reply`: each person's first
  # answer in the scene, in the order they answered, and none that is blank.
  test "a scene's replies are each person's first answer, and a blank answer is none" do
    scene = create(:scene)
    oda = create(:character, story: scene.story)
    ilse = create(:character, story: scene.story)
    mute = create(:character, story: scene.story)
    first = create(:interaction, scene: scene, character: oda, action: "\"Ask the prior.\"")
    create(:interaction, scene: scene, character: oda, action: "\"I said ask the prior.\"")
    second = create(:interaction, scene: scene, character: ilse, action: "Ilse nods.")
    create(:interaction, scene: scene, character: mute).update_column(:action, "  ")

    assert_equal [ first, second ], Playthrough::Paragraph.replies(scene.reload)
    assert_empty Playthrough::Paragraph.replies(create(:scene))
  end

  test "writing mode is a game a model narrates that nobody was invited to" do
    assert Playthrough::Paragraph.writing?(build(:playthrough))
    assert_not Playthrough::Paragraph.writing?(build(:playthrough, player: build(:player)))
    assert_not Playthrough::Paragraph.writing?(build(:playthrough, mode: "player_narrates"))
  end

  test "a draft is a scene with a model's words on it" do
    assert Playthrough::Paragraph.draft?(build(:scene, description: "You stand in the hall."))
    assert Playthrough::Paragraph.draft?(build(:scene, description: "The story closes.", resolved_action: "ending"))
    assert_not Playthrough::Paragraph.draft?(build(:scene, description: "  "))
    assert_not Playthrough::Paragraph.draft?(build(:scene, description: "You strike.", resolved_action: "attack"))
    assert_not Playthrough::Paragraph.draft?(build(:scene, description: "It ends.", resolved_action: "conclude"))
    assert_not Playthrough::Paragraph.draft?(build(:scene, description: "You wait.", engine_fallback: true))
  end

  test "it reads back the requests it stands in for, the act's first" do
    paragraph = build(:playthrough_paragraph, :captured)

    assert_equal "narration", paragraph.act_request["purpose"]
    assert_equal paragraph.prompt_digest, paragraph.act_request["prompt_digest"]
    assert_equal [], build(:playthrough_paragraph).would_ask
    assert_nil build(:playthrough_paragraph).act_request
  end

  test "a game is told one of two ways, narrated unless it says otherwise" do
    assert_equal "narrated", create(:playthrough).mode
    assert_not_predicate create(:playthrough), :player_narrates?
    assert_predicate build(:playthrough, mode: "player_narrates"), :player_narrates?

    assert_not_predicate build(:playthrough, mode: "sung"), :valid?
  end
end
