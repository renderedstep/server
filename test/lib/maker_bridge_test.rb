require "test_helper"
require "rake"
require "turbo/broadcastable/test_helper"
require Rails.root.join("lib/maker_bridge")

# The bridge from the Maker's letterbox to Infinitary's assistant. Intent: the
# owner's // lines, Maker-pane chat and presses are answered from Infinitary,
# only the owner's own words go through `say`, a reply later than 50 seconds
# still arrives, and sit down and stand up hold work for at most three hours.
#
# The relay is a stand-in script that records how it was called; the answer is
# the real `rake maker:answer` on the test database wherever a test needs to
# see an answer land on a line.
class MakerBridgeTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper

  setup do
    @root = Pathname.new(Dir.mktmpdir("maker-bridge"))
    @letterbox = @root.join("letterbox").tap(&:mkpath)
    @spool = @root.join("spool").tap(&:mkpath)
    @calls = @root.join("calls")
    @relay = @root.join("pocket-relay")
    @relay.write(<<~SH)
      #!/bin/sh
      printf '%s\\n' "$*" >> #{@calls}.args
      cat >> #{@calls}.words
      printf '\\n=====\\n' >> #{@calls}.words
      exit "$(cat #{@root}/exit 2>/dev/null || echo 3)"
    SH
    @relay.chmod(0o755)
    @now = Time.utc(2026, 12, 22, 9, 0, 0)
    @log = StringIO.new
    @procedure = "docs/maker-procedure.md"
  end

  teardown { FileUtils.remove_entry(@root) }

  def bridge(answer: ->(_id, _what) { MakerBridge::Result.new(true, "") })
    MakerBridge.new(letterbox: @letterbox, state: @root.join("state"), spool: @spool, answer: answer,
                    procedure: @procedure, relay: @relay.to_s, clock: -> { @now }, log: @log)
  end

  def post(id, channel: "direction", line: "a window over the stove", **more)
    @letterbox.join("maker-line-#{id}.json").write(JSON.generate({
      "event" => "line", "maker_line" => id, "channel" => channel, "line" => line,
      "story" => "The Pit at Pitmouth", "room" => "The Marsh Kitchen", "place" => "The Marsh House"
    }.merge(more.transform_keys(&:to_s))))
  end

  def relayed = @calls.sub_ext(".args").exist? ? @calls.sub_ext(".args").readlines(chomp: true) : []
  def relayed_words = @calls.sub_ext(".words").exist? ? @calls.sub_ext(".words").read.split("\n=====\n") : []

  def spool_record(id, **fields)
    @spool.join("marked").tap(&:mkpath).join("marked-line-#{id}.json").write(JSON.generate({ "id" => "marked-line-#{id}" }.merge(fields.transform_keys(&:to_s))))
  end

  test "a direction goes to the assistant as the owner's words, headed by its id, door, room and place, and once" do
    post(12)

    bridge.tick
    bridge.tick

    assert_equal [ "say --app marked --project TA --request-id marked-line-12 --json -" ], relayed
    words = relayed_words.sole
    assert_includes words, "Maker direction line 12, The Pit at Pitmouth, room The Marsh Kitchen in The Marsh House."
    assert_includes words, "Letterbox file: #{@letterbox.join('maker-line-12.json')}. Procedure: #{@procedure}."
    assert words.end_with?("a window over the stove")
  end

  test "words that are a shell command stay words: they go on standard input and nowhere else" do
    post(3, line: "$(touch #{@root}/pwned); `touch #{@root}/pwned2`")

    bridge.tick

    assert_not @root.join("pwned").exist?
    assert_not @root.join("pwned2").exist?
    assert_includes relayed_words.sole, "$(touch"
  end

  test "sit down and stand up go as notes, never as the owner's words" do
    post(1, channel: "session", line: "sit_down")
    post(2, channel: "session", line: "stand_up")

    bridge.tick

    assert_equal [ "note --app marked --source text-adventure-marked --project TA --request-id marked-line-1 --json -",
                   "note --app marked --source text-adventure-marked --project TA --request-id marked-line-2 --json -" ], relayed
    assert_includes relayed_words.first, "Hold other work: start no new background task"
    assert_includes relayed_words.last, "Release held work."
  end

  test "a relay that cannot save leaves the file unsent and it is tried again after thirty seconds, not before" do
    post(5)
    @root.join("exit").write("1")
    b = bridge

    b.tick
    @now += 10
    b.tick
    assert_equal 1, relayed.size

    @root.join("exit").write("3")
    @now += 25
    b.tick
    assert_equal 2, relayed.size
    @now += 60
    b.tick
    assert_equal 2, relayed.size
  end

  test "a line already answered in the folder is never sent again" do
    post(7)
    @letterbox.join("maker-line-7.reply.json").write(JSON.generate({ "kind" => "noted", "words" => "kept" }))

    bridge.tick

    assert_empty relayed
  end

  test "a press is sent with its button, but the press that made a line says nothing the line does not" do
    @letterbox.join("maker-line-8.press.json").write(JSON.generate(
      { "event" => "press", "maker_line" => 8, "kind" => "done", "press" => "undo", "line" => "a window", "made" => nil }
    ))
    @letterbox.join("maker-line-9.press.json").write(JSON.generate(
      { "event" => "press", "maker_line" => 9, "kind" => "talk", "press" => "make_it_so", "line" => "why", "made" => 10 }
    ))

    bridge.tick

    assert_equal [ "say --app marked --project TA --request-id marked-line-8-press --json -" ], relayed
    assert_includes relayed_words.sole, "button undo"
  end

  test "a chat answer waits while the relay is still following, however long, and is written the moment it arrives" do
    post(20, channel: "chat", line: "why did it not know mother?")
    bridge.tick

    spool_record(20, state: "sent", reply: { "words" => "Queued behind other work.", "problem" => false, "queued" => true })
    @now += 61
    bridge.tick
    assert_not @letterbox.join("maker-line-20.reply.json").exist?

    spool_record(20, state: "replied", reply: { "words" => "Because it only knows her as Annis.", "problem" => false },
                     cards: [ { "id" => "c1", "title" => "A longer answer on names" } ])
    bridge.tick

    written = JSON.parse(@letterbox.join("maker-line-20.reply.json").read)
    assert_equal "talk", written["kind"]
    assert_equal "Because it only knows her as Annis.\n\nMore in Infinitary: A longer answer on names.", written["words"]
  end

  test "the executable, run as its own process with no Rails, draws a chat answer whose relay record carries a card" do
    post(70, channel: "chat", line: "hello")
    rails = @root.join("rails.sh")
    rails.write("#!/bin/sh\nexit 0\n")
    rails.chmod(0o755)
    env = { "MAKER_LETTERBOX_DIR" => @letterbox.to_s, "MAKER_BRIDGE_RAILS" => rails.to_s, "MAKER_BRIDGE_RELAY" => @relay.to_s,
            "MAKER_BRIDGE_STATE" => @root.join("state").to_s, "POCKET_RELAY_SPOOL" => @spool.to_s }
    run = -> { Open3.capture2e(env, RbConfig.ruby, Rails.root.join("bin/maker-bridge").to_s, "--once") }
    run.call
    spool_record(70, state: "replied", reply: { "words" => "Short answer.", "problem" => false },
                     cards: [ { "id" => "c1", "title" => "Longer answer" } ])

    out, status = run.call

    assert status.success?, out
    assert_equal "Short answer.\n\nMore in Infinitary: Longer answer.", JSON.parse(@letterbox.join("maker-line-70.reply.json").read)["words"]
  end

  test "a chat message the relay gave up on is answered in the app's words, not left waiting" do
    post(21, channel: "chat", line: "hello")
    bridge.tick
    spool_record(21, state: "no_reply")

    bridge.tick

    words = JSON.parse(@letterbox.join("maker-line-21.reply.json").read)["words"]
    assert_includes words, "Infinitary did not answer this one (no reply)"
  end

  test "a reply the assistant marked as a problem is said to be one" do
    post(22, channel: "chat", line: "hello")
    bridge.tick
    spool_record(22, state: "replied", reply: { "words" => "Something broke.", "problem" => true })

    bridge.tick

    assert_equal "I could not answer that in Infinitary: Something broke.",
                 JSON.parse(@letterbox.join("maker-line-22.reply.json").read)["words"]
  end

  test "a direction is never answered from the relay's reply: it waits for the worker task's file" do
    post(30)
    bridge.tick
    spool_record(30, state: "replied", reply: { "words" => "On it.", "problem" => false })

    bridge.tick

    assert_not @letterbox.join("maker-line-30.reply.json").exist?
  end

  test "an answer file is run through maker:answer once, and a refusal goes back to the assistant once per version of the file" do
    runs = []
    refuse = ->(id, what) { runs << [ id, what ]; MakerBridge::Result.new(false, "Not answered: bad kind.") }
    @letterbox.join("maker-line-40.reply.json").write("{}")

    bridge(answer: refuse).tick
    bridge(answer: refuse).tick

    assert_equal [ [ "40", nil ] ], runs
    assert_equal 1, relayed.count { |args| args.include?("marked-refused-40-") }
    assert_includes relayed_words.sole, "Not answered: bad kind."

    sleep 0.01
    @letterbox.join("maker-line-40.reply.json").write('{"kind":"noted"}')
    ok = ->(id, what) { runs << [ id, what ]; MakerBridge::Result.new(true, "") }
    bridge(answer: ok).tick
    bridge(answer: ok).tick

    assert_equal [ [ "40", nil ], [ "40", nil ] ], runs
  end

  test "a press answer is run as a press, and a line the game already holds answered counts as done" do
    runs = []
    answer = lambda do |id, what|
      runs << [ id, what ]
      MakerBridge::Result.new(false, "Not answered: line #{id} is already answered.")
    end
    @letterbox.join("maker-line-41.press.reply.json").write('{"words":"Undone."}')
    @letterbox.join("maker-line-42.reply.json").write('{"kind":"noted","words":"x"}')

    bridge(answer: answer).tick
    bridge(answer: answer).tick

    assert_equal [ [ "41", "press" ], [ "42", nil ] ], runs.sort_by(&:first)
    assert_empty relayed
  end

  test "sit down holds for three hours with no line, a line renews it, and stand up ends it with no second note" do
    post(50, channel: "session", line: "sit_down")
    b = bridge
    b.tick
    assert_equal 1, relayed.size

    @now += 2 * 3600
    post(51)
    b.tick
    assert_equal 2, relayed.size # the line, not an expiry

    @now += 2 * 3600 + 59 * 60
    b.tick
    assert_equal 2, relayed.size

    @now += 2 * 60
    b.tick
    assert_equal 3, relayed.size
    assert_includes relayed.last, "--request-id marked-stand-up-"
    assert_includes relayed_words.last, "the sit-down hold ends"
    @now += 4 * 3600
    b.tick
    assert_equal 3, relayed.size
  end

  test "stand up before the three hours cancels the expiry" do
    post(60, channel: "session", line: "sit_down")
    b = bridge
    b.tick
    post(61, channel: "session", line: "stand_up")
    b.tick

    @now += 5 * 3600
    b.tick

    assert_equal 2, relayed.size
  end

  # THE WHOLE ROUND on the real task: the line is kept by the game, answered by
  # the bridge from the assistant's reply, and drawn on the line.
  class WithRails < ActiveSupport::TestCase
    include Turbo::Broadcastable::TestHelper

    setup do
      Rails.application.load_tasks unless Rake::Task.task_defined?("maker:answer")
      @root = Pathname.new(Dir.mktmpdir("maker-bridge-rails"))
      @letterbox = @root.join("letterbox").tap(&:mkpath)
      @spool = @root.join("spool").tap(&:mkpath)
      @relay = @root.join("pocket-relay")
      @relay.write("#!/bin/sh\necho \"$*\" >> #{@root}/relay.args\ncat >/dev/null\nexit 3\n")
      @relay.chmod(0o755)
      @had = ENV.key?(Playthrough::MakerLine::Letterbox::VARIABLE)
      @previous = ENV[Playthrough::MakerLine::Letterbox::VARIABLE]
      ENV[Playthrough::MakerLine::Letterbox::VARIABLE] = @letterbox.to_s
      @game = create(:playthrough, :in_scene)
    end

    teardown do
      @had ? ENV[Playthrough::MakerLine::Letterbox::VARIABLE] = @previous : ENV.delete(Playthrough::MakerLine::Letterbox::VARIABLE)
      FileUtils.remove_entry(@root)
    end

    def bridge
      answer = lambda do |id, what|
        task = Rake::Task["maker:answer"]
        task.reenable
        out = StringIO.new
        original = $stdout
        $stdout = out
        begin
          task.invoke(id, what)
          MakerBridge::Result.new(true, out.string)
        rescue SystemExit => e
          MakerBridge::Result.new(false, e.message)
        ensure
          $stdout = original
        end
      end
      MakerBridge.new(letterbox: @letterbox, state: @root.join("state"), spool: @spool, answer: answer,
                      procedure: "docs/maker-procedure.md", relay: @relay.to_s, log: StringIO.new)
    end

    test "a chat message typed in play is answered from the assistant's reply and drawn on the line" do
      chat = Playthrough::MakerLine.say!(@game, "why did it not know mother?", "t-1")
      b = bridge
      b.tick
      @spool.join("marked").tap(&:mkpath).join("marked-line-#{chat.id}.json").write(JSON.generate(
        { "state" => "replied", "reply" => { "words" => "Because it only knows her as Annis.", "problem" => false }, "cards" => [] }
      ))

      b.tick

      chat.reload
      assert_predicate chat, :answered?
      assert_equal [ "talk", "Because it only knows her as Annis." ], [ chat.reply_kind, chat.reply_words ]
    end

    test "a direction is answered by the worker task's reply file and drawn on the line, with its quote" do
      line = Playthrough::MakerLine.accept!(@game, "// a window over the stove", "t-2")
      b = bridge
      b.tick
      @letterbox.join("maker-line-#{line.id}.reply.json").write(JSON.generate(
        { "kind" => "done", "words" => "The kitchen has a window.", "quote" => "A narrow window over the stove." }
      ))

      b.tick

      assert_equal [ "done", "A narrow window over the stove." ], [ line.reload.reply_kind, line.reply_quote ]
    end

    test "a press is sent, answered by the worker task's press reply file, and drawn under the owner's choice" do
      line = Playthrough::MakerLine.accept!(@game, "// a window over the stove", "t-3")
      line.answer!(kind: "done", words: "The kitchen has a window.", quote: "A narrow window.")
      line.press!("undo")
      b = bridge
      b.tick
      assert_includes @root.join("relay.args").read, "marked-line-#{line.id}-press"
      @letterbox.join("maker-line-#{line.id}.press.reply.json").write(JSON.generate({ "words" => "Undone: the kitchen has no window again." }))

      b.tick

      assert_equal "Undone: the kitchen has no window again.", line.reload.press_reply
    end
  end
end
