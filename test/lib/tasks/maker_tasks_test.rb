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
    assert_equal "replace", streams.sole["action"]
    assert_equal ActionView::RecordIdentifier.dom_id(@line), streams.sole["target"]
    assert_includes streams.sole.to_html, "Undo"
  end

  test "every kind on the closed list can be answered" do
    Playthrough::MakerLine::KINDS.each do |kind|
      line = create(:playthrough_maker_line, playthrough: @line.playthrough)
      reply(line, kind: kind, words: "Words for #{kind}.", quote: "Quoted.")
      Rake::Task["maker:answer"].reenable

      answer(line.id)

      assert_equal kind, line.reload.reply_kind
    end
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

  def answer(id)
    out, = capture_io { Rake::Task["maker:answer"].invoke(id.to_s) }
    out
  end
end
