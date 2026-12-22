require "json"
require "fileutils"
require "open3"
require "pathname"
require "securerandom"
require "time"

# THE BRIDGE BETWEEN THE MAKER'S LETTERBOX AND INFINITARY'S ASSISTANT.
#
# `Playthrough::MakerLine::Letterbox` drops one whole JSON file per line and per
# press in `MAKER_LETTERBOX_DIR` and knows nothing about who reads it. This is
# the reader that hands each one to the assistant, and carries the answer back:
#
#   a line or press   -> `pocket-relay say` as the owner's own words. Only the
#                        owner can type into this game, so only these go as
#                        `say`; a sit-down or stand-up goes as a `note`, which
#                        asks for no reply. The relay saves each message to disk
#                        before it returns, so nothing is lost while Infinitary
#                        is closed, and its request id (`marked-line-<N>`,
#                        `marked-line-<N>-press`) makes a repeat change nothing.
#   a chat answer     -> the assistant's reply, read from the relay's spool
#                        record, written as `{kind: talk}` for `maker:answer`.
#                        The relay follows a reply past 50 seconds and for six
#                        hours, so a slow answer is still drawn when it comes.
#   a direction or press answer -> a worker task that changed the private world
#                        writes `maker-line-<N>.reply.json` (`.press.reply.json`)
#                        whole; this runs `maker:answer` on it.
#
# THE BRIDGE NEVER DECIDES WHAT AN ANSWER IS. A chat answer is the assistant's
# words verbatim; a direction's is the worker task's file, judged by
# `Playthrough::MakerLine#answer!` as ever. A refusal goes back to the assistant
# as a note so the file can be fixed, once per version of the file.
#
# THE SIT-DOWN HOLD IS ADVICE, NOT A SWITCH. The note says what to hold; nothing
# in the app enforces it. After three hours with no line the bridge sends the
# stand-up note itself, as the sit-down rule says, so a forgotten sit-down does
# not hold work for ever.
#
# PLAIN RUBY ONLY. `bin/maker-bridge` runs as its own process and never loads
# Rails, so nothing here may use ActiveSupport (`presence`, `blank?`, `1.hour`).
# The tests that run inside Rails cannot see that; `test/lib/maker_bridge_test.rb`
# also runs the executable.
#
# NOTHING FROM A LINE IS EVER PUT IN A SHELL: arguments are an array and the
# words go on standard input.
#
# STATE lives beside the bridge (`state`), never in the letterbox, which is the
# game's. Losing it resends at most what the relay has already saved under the
# same request id, and asks `maker:answer` again for lines it refuses as
# already answered, which the bridge treats as done.
class MakerBridge
  SIT_HOLD_SECONDS = 3 * 60 * 60
  RETRY_SECONDS = 30

  LINE_FILE = /\Amaker-line-(\d+)\.json\z/
  PRESS_FILE = /\Amaker-line-(\d+)\.press\.json\z/
  REPLY_FILE = /\Amaker-line-(\d+)\.reply\.json\z/
  PRESS_REPLY_FILE = /\Amaker-line-(\d+)\.press\.reply\.json\z/

  SAVED = [ 0, 3 ].freeze # pocket-relay exits 3 once a message is saved

  Result = Struct.new(:ok, :output)

  # `answer` is called as `answer.call(id, what)`, with `what` nil for a line or
  # "press" for a press, and answers a Result. `procedure` is the path the
  # message tells the assistant to follow.
  def initialize(letterbox:, state:, spool:, answer:, procedure:, relay: "pocket-relay",
                 clock: -> { Time.now }, log: $stderr)
    @letterbox = Pathname.new(letterbox)
    @state = Pathname.new(state)
    @spool = Pathname.new(spool)
    @answer = answer
    @procedure = procedure
    @relay = relay
    @clock = clock
    @log = log
    @retry_at = {}
  end

  def tick
    now = @clock.call
    send_new(now)
    follow_chats
    answer_replies
    expire_sit_down(now)
  end

  private

  def names = @letterbox.directory? ? @letterbox.children.select(&:file?).map { |p| p.basename.to_s } : []

  def mark(kind, key) = (@state.join(kind).tap(&:mkpath).join(key).write(@clock.call.utc.iso8601))
  def marked?(kind, key) = @state.join(kind, key).exist?

  # ---- the owner's words, out ------------------------------------------------

  def send_new(now)
    names.filter_map { |name| [ ::Regexp.last_match(1).to_i, name ] if name.match(LINE_FILE) || name.match(PRESS_FILE) }
         .sort.each do |id, name|
      next if marked?("sent", name)
      next if answered_already?(name, id)
      next if (@retry_at[name] || now) > now

      document = read_json(@letterbox.join(name)) or next
      press = name.match?(PRESS_FILE)
      # "Make it so" posts the direction it makes as a line of its own, which
      # carries the same words, so its press says nothing more.
      next mark("sent", name) if press && document["made"]

      verb = document["channel"] == "session" && !press ? "note" : "say"
      request_id = press ? "marked-line-#{id}-press" : "marked-line-#{id}"
      if deliver(verb, request_id, words_for(document, name, id, press))
        mark("sent", name)
        track_sit_down(document, now) if verb == "note"
        track_line(now) if verb == "say" && !press
      else
        @retry_at[name] = now + RETRY_SECONDS
      end
    end
  end

  # A line whose answer file is already beside it was answered before this
  # bridge ran (an earlier folder, say), so it is never re-sent.
  def answered_already?(name, id)
    reply = name.match?(PRESS_FILE) ? "maker-line-#{id}.press.reply.json" : "maker-line-#{id}.reply.json"
    @letterbox.join(reply).file?
  end

  def words_for(document, name, id, press)
    file = @letterbox.join(name)
    head = if press
      "Maker press on line #{id} (answer kind #{document['kind']}, button #{document['press']}) in the Marked game, " \
      "#{document['line'].to_s.inspect}."
    elsif document["channel"] == "session"
      "Maker session line #{id}: the owner #{document['line'] == 'sit_down' ? 'sat down to play' : 'stood up'}."
    else
      "Maker #{document['channel']} line #{id}, #{document['story']}, room #{document['room'] || 'none'}" \
      "#{" in #{document['place']}" if document['place']}."
    end
    body = press || document["channel"] == "session" ? hold_words(document, press) : document["line"].to_s
    [ head, "Letterbox file: #{file}. Procedure: #{@procedure}.", "", body ].join("\n").strip
  end

  def hold_words(document, press)
    return "" if press
    if document["line"] == "sit_down"
      "Hold other work: start no new background task, and answer Maker lines first, until the stand-up note or 3 hours with no line."
    else
      "Release held work."
    end
  end

  def deliver(verb, request_id, words)
    args = [ @relay, verb, "--app", "marked", "--project", "TA", "--request-id", request_id, "--json", "-" ]
    args[4, 0] = [ "--source", "text-adventure-marked" ] if verb == "note"
    out, status = Open3.capture2e(*args, stdin_data: words)
    return true if SAVED.include?(status.exitstatus)

    log "relay #{verb} #{request_id} exited #{status.exitstatus}: #{out.strip}"
    false
  rescue SystemCallError => e
    log "relay #{verb} #{request_id} did not run: #{e.message}"
    false
  end

  # ---- the sit-down hold -----------------------------------------------------

  def track_sit_down(document, now)
    sitting = @state.join("sitting")
    if document["line"] == "sit_down"
      @state.mkpath
      sitting.write(now.utc.iso8601)
    else
      sitting.delete if sitting.exist?
    end
  end

  def track_line(now)
    sitting = @state.join("sitting")
    sitting.write(now.utc.iso8601) if sitting.exist?
  end

  def expire_sit_down(now)
    sitting = @state.join("sitting")
    return unless sitting.exist?
    return if now - Time.parse(sitting.read) < SIT_HOLD_SECONDS

    sitting.delete
    deliver("note", "marked-stand-up-#{now.to_i}",
            "Maker session: 3 hours with no line from the owner, so the sit-down hold ends. Release held work.")
  end

  # ---- a chat answer, back ---------------------------------------------------

  def follow_chats
    names.filter_map { |name| ::Regexp.last_match(1).to_i if name.match(LINE_FILE) }.sort.each do |id|
      name = "maker-line-#{id}.json"
      next unless marked?("sent", name)
      next if @letterbox.join("maker-line-#{id}.reply.json").file? || marked?("answered", id.to_s)

      document = read_json(@letterbox.join(name)) or next
      next unless document["channel"] == "chat"

      record = read_json(@spool.join("marked", "marked-line-#{id}.json")) or next
      words = chat_words(record) or next
      write_reply(id, { "kind" => "talk", "words" => words })
    end
  end

  # What the assistant said, or nil while there is nothing to draw yet. A
  # message the relay gave up on is answered in the app's own words rather than
  # left reading "The Maker is reading this" for ever.
  def chat_words(record)
    case record["state"]
    when "replied"
      reply = record["reply"]
      return unless reply.is_a?(Hash) && reply["words"].is_a?(String) && !reply["words"].strip.empty?
      return "I could not answer that in Infinitary: #{reply['words'].strip}" if reply["problem"]

      titles = Array(record["cards"]).filter_map do |card|
        title = card["title"].to_s.strip if card.is_a?(Hash)
        title unless title.nil? || title.empty?
      end
      reply["words"].strip + (titles.empty? ? "" : "\n\nMore in Infinitary: #{titles.join('; ')}.")
    when "failed", "no_reply"
      "Infinitary did not answer this one (#{record['state'].tr('_', ' ')}). Ask again, or look in Infinitary."
    end
  end

  def write_reply(id, document)
    path = @letterbox.join("maker-line-#{id}.reply.json")
    draft = @letterbox.join(".#{path.basename}.#{SecureRandom.hex(4)}.tmp")
    draft.write(JSON.pretty_generate(document) + "\n")
    File.rename(draft, path)
  end

  # ---- an answer, drawn ------------------------------------------------------

  def answer_replies
    names.each do |name|
      if (m = name.match(PRESS_REPLY_FILE))
        run_answer(name, m[1], "press")
      elsif (m = name.match(REPLY_FILE))
        run_answer(name, m[1], nil)
      end
    end
  end

  def run_answer(name, id, what)
    key = what ? "#{id}.press" : id
    return if marked?("answered", key)

    path = @letterbox.join(name)
    version = "#{path.mtime.to_f}-#{path.size}"
    return if marked?("refused", "#{key}-#{version}")

    result = @answer.call(id, what)
    if result.ok || result.output.to_s.match?(/already answered|already acknowledged/)
      mark("answered", key)
    else
      mark("refused", "#{key}-#{version}")
      log "maker:answer #{key} refused: #{result.output.to_s.strip}"
      deliver("note", "marked-refused-#{key}-#{version}",
              "Maker answer for line #{id}#{' press' if what} was refused. Fix #{path} and the bridge tries again: " \
              "#{result.output.to_s.strip}")
    end
  end

  def read_json(path)
    document = JSON.parse(path.read)
    document if document.is_a?(Hash)
  rescue JSON::ParserError, SystemCallError => e
    log "#{path} unreadable: #{e.message}"
    nil
  end

  def log(message) = @log.puts("maker-bridge: #{message}")
end
