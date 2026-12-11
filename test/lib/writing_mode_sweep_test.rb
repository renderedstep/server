require "test_helper"

# WRITING MODE, WALKED THROUGH THE SESSION WITH NOBODY AT THE KEYBOARD. The
# engine holds `revise_paragraph` to its own promises (its
# tests/writing_mode.rs); this walks it where every front end does --
# `Playthrough::Session#play` and `#revise_paragraph!` -- on a sweep world, on
# a scratch copy of the database (`PlaysOnRust`), under
# `EngineSweep.without_a_model`, with every model call the turns make answered
# by the engine's own replay, in order.
#
# A GAME THE OWNER PLAYS: the opening, then a conversation, each drafted by a
# model. The opening is kept, then edited; the conversation is rewritten in
# words the check has something to say about. After each it holds the
# records to the plan's promises: the row keeps the owner's words and which of
# the three it was, a keep copies the draft, a second revision replaces the
# first, the check leaves a note and refuses nothing, the scene keeps the
# draft, a verdict on the draft stands, and a kept draft is never in the
# owner's reference set. Then it holds the refusals: an empty box, a game an
# invited player plays, and a game the player narrates.
class WritingModeSweepTest < ActiveSupport::TestCase
  include PlaysOnRust

  WORLD = "lib/engine_sweep/worlds/a-bell-nobody-has-rung.yml".freeze

  test "the owner keeps, edits and rewrites the drafts of the opening and a conversation" do
    EngineSweep.without_a_model do
      game = begin_playing
      session = Playthrough::Session.new(game)
      opening = game.current_scene
      draft = opening.description
      assert Playthrough::Paragraph.draft?(opening), "the opening is a model's draft"

      kept = session.revise_paragraph!(opening, "kept", "these words are ignored")
      assert_equal [ "kept", draft ], [ kept.revision, kept.text ], "a keep copies the draft's words"
      assert_predicate kept, :checked?
      assert_equal "owner", kept.consent
      assert_nil kept.character_id

      edited = session.revise_paragraph!(opening, "edited", "  #{draft} The hall smells of candle smoke.  ")
      assert_equal kept.id, edited.id, "a second revision replaces the first"
      assert_equal [ "edited", "#{draft} The hall smells of candle smoke." ], [ edited.revision, edited.text ]
      assert_equal draft, opening.reload.description, "the scene keeps the draft"

      talked = replying(*conversation) { session.play("/talk Oda") }
      assert_kind_of Scene, talked
      assert Playthrough::Paragraph.draft?(talked), "a conversation is a model's draft"
      Playthrough::Feedback.record(playthrough: game, scene: talked, verdict: "good")

      protagonist = game.story.protagonist.fullname
      rewritten = session.revise_paragraph!(talked, "rewritten", "#{protagonist} stands there and")
      assert_equal "rewritten", rewritten.revision
      assert_equal %w[third_person_protagonist truncated_prose], rewritten.notes.map(&:code).sort,
                   "the check notes what is wrong with the rewrite, and keeps it"
      assert_equal "#{protagonist} stands there and", rewritten.reload.text
      assert_equal "good", game.feedbacks.find_by(scene: talked).verdict, "a verdict judges the draft, which stands"
      assert_not_predicate game.paragraphs.written, :exists?, "a revision is not a paragraph the player narrated"

      assert_equal 2, game.paragraphs.for_scenes.count
      assert_equal [ "kept", draft ], session.revise_paragraph!(opening, "kept").then { |row| [ row.revision, row.text ] },
                   "keeping after an edit goes back to the draft's words"
      assert_empty Playthrough::Paragraph.eligible.where(playthrough: game),
                   "no revision stands beside a request yet, so none is in the set"
    end
  end

  test "an empty box is refused, and a game an invited player plays and one the player narrates have no drafts to keep" do
    EngineSweep.without_a_model do
      game = begin_playing
      session = Playthrough::Session.new(game)

      refused = assert_raises(Playthrough::RustEngine::EngineError) { session.revise_paragraph!(game.current_scene, "rewritten", "   ") }
      assert_equal "no_words", refused.kind
      refused = assert_raises(Playthrough::RustEngine::EngineError) { session.revise_paragraph!(game.current_scene, "sung", "La.") }
      assert_equal "unsupported", refused.kind

      invited = begin_playing(player: create(:player))
      assert_not Playthrough::Paragraph.writing?(invited)
      refused = assert_raises(Playthrough::RustEngine::EngineError) do
        Playthrough::Session.new(invited).revise_paragraph!(invited.current_scene, "kept")
      end
      assert_equal "invited", refused.kind

      narrating = begin_playing(mode: "player_narrates")
      assert_not Playthrough::Paragraph.writing?(narrating)
      refused = assert_raises(Playthrough::RustEngine::EngineError) do
        Playthrough::Session.new(narrating).revise_paragraph!(narrating.current_scene, "kept")
      end
      assert_equal "no_draft", refused.kind

      assert_empty Playthrough::Paragraph.all
    end
  end

  # STAGE 2: WHAT THE PERSON SAID. On a conversation the person's own answer
  # is a line of its own beside the scene's paragraph: kept, then edited, then
  # rewritten in words the check has something to say about, and the
  # paragraph and the answer the model wrote left as they were.
  test "the owner keeps, edits and rewrites what a person said, beside the paragraph" do
    EngineSweep.without_a_model do
      game = begin_playing
      session = Playthrough::Session.new(game)
      talked = replying(*conversation) { session.play("/talk Oda") }
      reply = Playthrough::Paragraph.replies(talked).sole
      oda = reply.character
      said = "Oda leans on her broom. \"The bell? Ask the prior.\""
      assert_equal [ "Oda", said ], [ oda.fullname, reply.action ]

      kept = session.revise_line!(talked, oda, "kept", "these words are ignored")
      assert_equal [ "kept", said, oda.id ], [ kept.revision, kept.text, kept.character_id ], "a keep copies the answer"
      assert_predicate kept, :checked?
      assert_empty kept.notes, "the person's own answer passes the check"
      assert_equal "owner", kept.consent

      edited = session.revise_line!(talked, oda, "edited", "  Oda leans on her broom. \"Ask the prior, and leave me be.\"  ")
      assert_equal kept.id, edited.id, "a second revision replaces the first"
      assert_equal [ "edited", "Oda leans on her broom. \"Ask the prior, and leave me be.\"" ], [ edited.revision, edited.text ]

      paragraph = session.revise_paragraph!(talked, "kept")
      assert_not_equal paragraph.id, edited.id, "the line and the paragraph are two rows"
      assert_equal [ paragraph ], game.paragraphs.for_scenes.to_a, "the line is never read as the scene's paragraph"
      assert_equal [ edited ], game.paragraphs.lines.to_a

      protagonist = game.story.protagonist.fullname
      rewritten = session.revise_line!(talked, oda, "rewritten", "\"#{protagonist} stands there and")
      assert_equal edited.id, rewritten.id
      assert_includes rewritten.notes.map(&:code), "truncated_prose", "the check notes what is wrong with the line, and keeps it"
      assert_equal "\"#{protagonist} stands there and", rewritten.reload.text

      assert_equal said, reply.reload.action, "the interaction keeps the answer the model wrote"
      assert_equal "Oda leans on her broom and tells you to ask the prior about the bell.", talked.reload.description
      assert_equal "kept", paragraph.reload.revision, "the paragraph is untouched by the line"
      assert_empty Playthrough::Paragraph.eligible.where(playthrough: game), "no line is in the owner's reference set"
    end
  end

  # THE PERSON ANSWERED BEFORE THE NARRATOR RAN, so a turn whose narration
  # failed still has a line the owner may make theirs -- and no paragraph.
  test "a conversation whose narration failed still has the person's line, and no paragraph" do
    EngineSweep.without_a_model do
      game = begin_playing
      session = Playthrough::Session.new(game)
      answer, = conversation
      talked = replying(answer, reply(:"interaction-narration", failure: :provider, message: "down")) { session.play("/talk Oda") }
      assert_kind_of Scene, talked
      assert_predicate talked, :engine_fallback?
      assert_not Playthrough::Paragraph.draft?(talked)
      oda = Playthrough::Paragraph.replies(talked).sole.character

      assert_equal "kept", session.revise_line!(talked, oda, "kept").revision
      refused = assert_raises(Playthrough::RustEngine::EngineError) { session.revise_paragraph!(talked, "kept") }
      assert_equal "no_draft", refused.kind
    end
  end

  test "a person who said nothing, a scene with no conversation and an empty box are refused" do
    EngineSweep.without_a_model do
      game = begin_playing
      session = Playthrough::Session.new(game)
      opening = game.current_scene
      talked = replying(*conversation) { session.play("/talk Oda") }
      protagonist = game.story.protagonist

      refused = assert_raises(Playthrough::RustEngine::EngineError) { session.revise_line!(talked, protagonist, "kept") }
      assert_equal "no_draft", refused.kind, "the protagonist answered nobody here"
      oda = Playthrough::Paragraph.replies(talked).sole.character
      refused = assert_raises(Playthrough::RustEngine::EngineError) { session.revise_line!(opening, oda, "kept") }
      assert_equal "no_draft", refused.kind, "nobody talked in the opening"
      refused = assert_raises(Playthrough::RustEngine::EngineError) { session.revise_line!(talked, oda, "rewritten", "  ") }
      assert_equal "no_words", refused.kind

      invited = begin_playing(player: create(:player))
      refused = assert_raises(Playthrough::RustEngine::EngineError) do
        Playthrough::Session.new(invited).revise_line!(talked, oda, "kept")
      end
      assert_equal "invited", refused.kind

      assert_empty Playthrough::Paragraph.all
    end
  end

  private

  def begin_playing(player: nil, mode: "narrated")
    @story ||= WorldSeed::Loader.load_file(Rails.root.join(WORLD))
    Playthrough::Session.begin!(@story, player: player, mode: mode).playthrough
  end

  # A conversation is two passes: the person answers as themselves, then the
  # narrator writes the paragraph around the answer.
  def conversation
    [ reply(:character, { "pre_thought" => "A visitor.", "pre_feeling" => "patient",
                          "action" => "Oda leans on her broom. \"The bell? Ask the prior.\"",
                          "post_thought" => "She will not let it lie.", "post_feeling" => "dry",
                          "inner_resolution" => "I will finish the floor.", "engine_action" => "none" }),
      reply(:"interaction-narration", "Oda leans on her broom and tells you to ask the prior about the bell.") ]
  end
end
