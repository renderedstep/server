# THE MAKER'S ANSWER, TAKEN. A line to the Maker -- a `//` line typed in play,
# or a message from the play page's chat panel -- is kept as a
# `Playthrough::MakerLine` and posted to the letterbox (`MAKER_LETTERBOX_DIR`);
# whatever reads the letterbox answers by writing `maker-line-<ID>.reply.json`
# beside the line's own file and running this:
#
#   MAKER_LETTERBOX_DIR=<dir> bin/rails 'maker:answer[ID]'
#
# The reply is a JSON object: `kind`, one of the kinds the line's door is
# answered with (`Playthrough::MakerLine::ANSWERS`: a direction's five, or
# `talk` for a chat message); `words`, the answer's own words; `quote`, the
# words it quotes, which a `done` and a `clash` must carry; and `proposal`, the
# one direction a `talk` may propose, drawn as "Make it so". The kind is judged
# against the closed list and anything that does not fit is refused, with
# nothing written. An answer that fits is written onto the line once and drawn
# on every play page open on the game -- in the log and in the panel -- over
# the cable it already listens on, with no reload.
#
# A PRESS IS ANSWERED THE SAME WAY, with `press` after the id: the reader writes
# `maker-line-<ID>.press.reply.json`, a JSON object whose `words` say what the
# press did ("Undone: the kitchen has no window again."), and runs
#
#   MAKER_LETTERBOX_DIR=<dir> bin/rails 'maker:answer[ID,press]'
#
# which writes it under the owner's "You chose: ..." once, so the owner sees
# that an undo happened rather than only that it was asked for.
#
# Offline: no model call, no network.
namespace :maker do
  desc "Write the Maker's answer to line ID (or, with press, to its press) from the letterbox " \
       "(MAKER_LETTERBOX_DIR) onto the line, and redraw it in play"
  task :answer, [ :id, :what ] => :environment do |_task, args|
    id = args[:id].presence or abort "Which line? bin/rails 'maker:answer[ID]' or 'maker:answer[ID,press]'."
    what = args[:what].presence
    abort "Answer what? Only 'press' follows the id, not #{what.inspect}." unless what.nil? || what == "press"
    maker_line = Playthrough::MakerLine.find_by(id: id) or abort "There is no line to the Maker with id #{id}."
    letterbox = Playthrough::MakerLine::Letterbox

    begin
      if what
        maker_line.acknowledge_press!(letterbox.press_reply(maker_line))
      else
        maker_line.answer!(**letterbox.reply(maker_line))
      end
    rescue letterbox::Unreadable, Playthrough::MakerLine::Refused => e
      abort "Not answered: #{e.message}."
    rescue ActiveRecord::RecordInvalid => e
      kinds = Playthrough::MakerLine::ANSWERS.fetch(maker_line.channel, [])
      abort "Not answered: #{e.record.errors.full_messages.to_sentence} " \
            "(a #{maker_line.channel} line's kinds are #{kinds.join(', ').presence || 'none'})."
    end

    maker_line.broadcast_redrawn!
    # THE BROADCAST IS WRITTEN BEFORE THE PROCESS ENDS. Solid Cable queues a
    # broadcast for a writer thread and returns, and a task this short exits
    # before that thread writes it -- measured in a browser: the answer was on
    # the row and the page never heard. Shutting the adapter down drains its
    # queue; nothing in this process broadcasts after it.
    ActionCable.server.pubsub.shutdown
    if what
      puts "Answered the press on line #{maker_line.id} (#{maker_line.press}): #{maker_line.press_reply}"
    else
      puts "Answered line #{maker_line.id} (#{maker_line.reply_kind}): #{maker_line.reply_words}"
    end
  end
end
