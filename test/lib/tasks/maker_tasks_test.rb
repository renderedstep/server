require "test_helper"
require "rake"
require "turbo/broadcastable/test_helper"

# `rake maker:answer[ID]`: a reply file from the letterbox, judged against the
# closed kinds, written onto the line once and drawn on the play page over the
# cable. Offline; no model call.
class MakerTasksTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper

  Letterbox = Playthrough::MakerLine::Letterbox

  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("maker:answer")
    Rake::Task["maker:answer"].reenable
    @dir = Pathname.new(Dir.mktmpdir("letterbox"))
    @had = ENV.key?(Letterbox::VARIABLE)
    @previous = ENV[Letterbox::VARIABLE]
    ENV[Letterbox::VARIABLE] = @dir.to_s
    @line = create(:playthrough_maker_line)
  end

  teardown do
    @had ? ENV[Letterbox::VARIABLE] = @previous : ENV.delete(Letterbox::VARIABLE)
    FileUtils.remove_entry(@dir)
  end

  test "an answer that fits is written onto the line and redrawn where it stands" do
    reply(kind: "done", words: "The kitchen now has a window over the stove.", quote: "A narrow window.")

    streams = capture_turbo_stream_broadcasts(@line.playthrough) { @out = answer(@line.id) }

    @line.reload
    assert_predicate @line, :answered?
    assert_equal "done", @line.reply_kind
    assert_equal "A narrow window.", @line.reply_quote
    assert_includes @out, "Answered line #{@line.id} (done)"
    assert_equal [ @line.dom_id_in(:log), @line.dom_id_in(:thread) ], streams.map { |s| s["target"] }
    streams.each do |stream|
      assert_equal "replace", stream["action"]
      assert_includes stream.to_html, "Undo"
    end
  end

  test "every direction kind on the closed list can be answered" do
    Playthrough::MakerLine::ANSWERS.fetch("direction").each do |kind|
      line = create(:playthrough_maker_line, playthrough: @line.playthrough)
      reply(line, kind: kind, words: "Words for #{kind}.", quote: "Quoted.")
      Rake::Task["maker:answer"].reenable

      answer(line.id)

      assert_equal kind, line.reload.reply_kind
    end
  end

  test "a chat message is answered with talk and a proposal, drawn in the thread with Make it so" do
    chat = create(:playthrough_maker_line, :chat, playthrough: @line.playthrough)
    reply(chat, kind: "talk", words: "A window would give the cook the yard.", proposal: "There is a window over the stove.")

    streams = capture_turbo_stream_broadcasts(chat.playthrough) { answer(chat.id) }

    chat.reload
    assert_equal [ "talk", "There is a window over the stove." ], [ chat.reply_kind, chat.reply_proposal ]
    assert_equal [ chat.dom_id_in(:thread) ], streams.map { |s| s["target"] }
    assert_includes streams.sole.to_html, "Make it so: There is a window over the stove."
  end

  test "a chat message is not answered with a direction's kind, nor a direction with talk" do
    chat = create(:playthrough_maker_line, :chat, playthrough: @line.playthrough)
    reply(chat, kind: "done", words: "Done.", quote: "A window.")
    error = assert_raises(SystemExit) { answer(chat.id) }
    assert_not error.success?
    assert_predicate chat.reload, :pending?

    reply(kind: "talk", words: "Why not?")
    Rake::Task["maker:answer"].reenable
    assert_raises(SystemExit) { answer(@line.id) }
    assert_predicate @line.reload, :pending?
  end

  test "a press is answered with its own file, written under the choice and redrawn in both places" do
    line = create(:playthrough_maker_line, :done, playthrough: @line.playthrough, press: "undo", pressed_at: Time.current)
    Letterbox.press_reply_path(line).write({ words: "Undone: the kitchen has no window again." }.to_json)

    streams = capture_turbo_stream_broadcasts(line.playthrough) { @out = answer(line.id, "press") }

    assert_equal "Undone: the kitchen has no window again.", line.reload.press_reply
    assert_includes @out, "Answered the press on line #{line.id} (undo)"
    assert_equal [ line.dom_id_in(:log), line.dom_id_in(:thread) ], streams.map { |s| s["target"] }
    streams.each { |stream| assert_includes stream.to_html, "Undone: the kitchen has no window again." }
  end

  test "a press answer for a line with no press, a second one, or an unknown mode is refused" do
    Letterbox.press_reply_path(@line).write({ words: "Undone." }.to_json)
    assert_raises(SystemExit) { answer(@line.id, "press") }

    line = create(:playthrough_maker_line, :done, playthrough: @line.playthrough, press: "undo", pressed_at: Time.current,
                                                  press_reply: "Undone.")
    Letterbox.press_reply_path(line).write({ words: "Again." }.to_json)
    Rake::Task["maker:answer"].reenable
    assert_raises(SystemExit) { answer(line.id, "press") }
    assert_equal "Undone.", line.reload.press_reply

    Rake::Task["maker:answer"].reenable
    assert_raises(SystemExit) { answer(line.id, "pressed") }
  end

  test "a kind off the list is refused and nothing is written or drawn" do
    reply(kind: "maybe", words: "Perhaps.")

    streams = capture_turbo_stream_broadcasts(@line.playthrough) do
      error = assert_raises(SystemExit) { answer(@line.id) }
      assert_not error.success?
    end

    assert_predicate @line.reload, :pending?
    assert_empty streams
  end

  test "a missing reply, a line already answered, and an unknown line are refused" do
    assert_raises(SystemExit) { answer(@line.id) }
    assert_predicate @line.reload, :pending?

    answered = create(:playthrough_maker_line, :noted, playthrough: @line.playthrough)
    reply(answered, kind: "cannot", words: "No.")
    Rake::Task["maker:answer"].reenable
    assert_raises(SystemExit) { answer(answered.id) }
    assert_equal "noted", answered.reload.reply_kind

    Rake::Task["maker:answer"].reenable
    assert_raises(SystemExit) { answer(0) }
  end

  private

  def reply(line = @line, **document)
    Letterbox.reply_path(line).write(document.to_json)
  end

  def answer(id, what = nil)
    out, = capture_io { Rake::Task["maker:answer"].invoke(*[ id.to_s, what ].compact) }
    out
  end
end
