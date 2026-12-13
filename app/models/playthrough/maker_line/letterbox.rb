require "open3"

# WHERE A LINE TO THE MAKER IS POSTED, AND WHERE ITS ANSWER IS PICKED UP.
#
# The server knows one thing about whatever answers a `//` line: a directory,
# named by `MAKER_LETTERBOX_DIR`. Every new line drops one small JSON file
# there, and so does every press on an answer; an answer comes back as a file
# beside them, read by `rake maker:answer`. Nothing here knows who reads the
# directory, or how; it is a file and a name, so the code stays generic and
# nothing private is in it.
#
# UNSET MEANS NOTHING. With no directory named, no file is written and nothing
# else changes: the line is still kept and drawn, and simply waits.
#
# ONE FILE, WRITTEN WHOLE. A reader watching the directory must never see a
# half-written file, so each is written under a dot-name beside its final one
# and renamed into place -- a rename within one directory is atomic. A watcher
# wakes on the rename.
#
# THE NAMES, for line 12:
#   maker-line-12.json         the line            (`.post`)
#   maker-line-12.press.json   the owner's press   (`.post_press`)
#   maker-line-12.reply.json   the answer          (`.reply`; written by the reader)
#
# NOTHING BLOCKS PLAY. A letterbox that cannot be written to is logged and
# passed over: the row is the record, and the file is only the wake.
class Playthrough::MakerLine::Letterbox
  VARIABLE = "MAKER_LETTERBOX_DIR".freeze

  # The answer a reply file holds is not one `rake maker:answer` can take.
  class Unreadable < StandardError; end

  def self.directory
    named = ENV[VARIABLE].presence
    Pathname.new(named).expand_path if named
  end

  def self.line_path(line) = directory&.join("maker-line-#{line.id}.json")
  def self.press_path(line) = directory&.join("maker-line-#{line.id}.press.json")
  def self.reply_path(line) = directory&.join("maker-line-#{line.id}.reply.json")

  # THE LINE, POSTED: what was said, through which door, where, and which code
  # was running. Answers the path written, or nil when there is no letterbox.
  def self.post(line)
    scene = line.scene
    write(line_path(line), {
      "event" => "line",
      "maker_line" => line.id,
      "playthrough" => line.playthrough_id,
      "channel" => line.channel,
      "line" => line.text,
      "story" => line.playthrough.story.title,
      "room" => scene&.location&.name,
      "place" => scene&.location&.containing_place&.name,
      "scene" => scene&.id,
      "git_sha" => git_sha,
      "written_at" => line.created_at.utc.iso8601
    })
  end

  # THE PRESS, POSTED: which button, on which line's answer of which kind.
  def self.post_press(line)
    write(press_path(line), {
      "event" => "press",
      "maker_line" => line.id,
      "playthrough" => line.playthrough_id,
      "channel" => line.channel,
      "line" => line.text,
      "kind" => line.reply_kind,
      "press" => line.press,
      "git_sha" => git_sha,
      "written_at" => line.pressed_at.utc.iso8601
    })
  end

  # THE ANSWER WAITING FOR `line`, as `{kind:, words:, quote:}` for
  # `Playthrough::MakerLine#answer!`, which is what judges it. Only the shape is
  # checked here: a JSON object, its kind and words strings, its quote a string
  # or absent.
  def self.reply(line)
    path = reply_path(line) or raise Unreadable, "#{VARIABLE} is not set, so there is no letterbox to read an answer from"
    raise Unreadable, "there is no answer for line #{line.id} at #{path}" unless path.file?

    document = JSON.parse(path.read)
    raise Unreadable, "#{path} does not hold a JSON object" unless document.is_a?(Hash)

    kind, words, quote = document.values_at("kind", "words", "quote")
    raise Unreadable, "#{path} has no kind" unless kind.is_a?(String)
    raise Unreadable, "#{path} has no words" unless words.is_a?(String)
    raise Unreadable, "#{path} has a quote that is not a string" unless quote.nil? || quote.is_a?(String)

    { kind: kind, words: words, quote: quote }
  rescue JSON::ParserError => e
    raise Unreadable, "#{path} is not JSON: #{e.message}"
  end

  # THE COMMIT THIS PROCESS IS RUNNING, once per process, or nil where there is
  # no git to ask.
  def self.git_sha
    return @git_sha if defined?(@git_sha)

    out, status = Open3.capture2("git", "rev-parse", "HEAD", chdir: Rails.root.to_s, err: File::NULL)
    @git_sha = status.success? ? out.strip.presence : nil
  rescue SystemCallError
    @git_sha = nil
  end

  def self.write(path, document)
    return nil if path.nil?

    path.dirname.mkpath
    draft = path.dirname.join(".#{path.basename}.#{SecureRandom.hex(4)}.tmp")
    draft.write(JSON.pretty_generate(document) + "\n")
    File.rename(draft, path)
    path
  rescue SystemCallError => e
    Rails.logger.error { "Maker letterbox not written at #{path}: #{e.class}: #{e.message}" }
    draft&.delete if draft&.exist?
    nil
  end
  private_class_method :write
end
