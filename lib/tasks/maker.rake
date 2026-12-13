# THE MAKER'S ANSWER, TAKEN. A `//` line typed in play is kept as a
# `Playthrough::MakerLine` and posted to the letterbox (`MAKER_LETTERBOX_DIR`);
# whatever reads the letterbox answers by writing `maker-line-<ID>.reply.json`
# beside the line's own file and running this:
#
#   MAKER_LETTERBOX_DIR=<dir> bin/rails 'maker:answer[ID]'
#
# The reply is a JSON object: `kind`, one of `Playthrough::MakerLine::KINDS`;
# `words`, the answer's own words; and `quote`, the words it quotes, which a
# `done` and a `clash` must carry. The kind is judged against the closed list
# and anything that does not fit is refused, with nothing written. An answer
# that fits is written onto the line once and drawn on every play page open on
# the game, over the cable it already listens on, with no reload.
#
# Offline: no model call, no network.
namespace :maker do
  desc "Write the Maker's answer to line ID from the letterbox (MAKER_LETTERBOX_DIR) onto the line, and redraw it in play"
  task :answer, [ :id ] => :environment do |_task, args|
    id = args[:id].presence or abort "Which line? bin/rails 'maker:answer[ID]'."
    maker_line = Playthrough::MakerLine.find_by(id: id) or abort "There is no line to the Maker with id #{id}."

    begin
      maker_line.answer!(**Playthrough::MakerLine::Letterbox.reply(maker_line))
    rescue Playthrough::MakerLine::Letterbox::Unreadable, Playthrough::MakerLine::Refused => e
      abort "Not answered: #{e.message}."
    rescue ActiveRecord::RecordInvalid => e
      abort "Not answered: #{e.record.errors.full_messages.to_sentence} " \
            "(the kinds are #{Playthrough::MakerLine::KINDS.join(', ')})."
    end

    maker_line.broadcast_redrawn!
    # THE BROADCAST IS WRITTEN BEFORE THE PROCESS ENDS. Solid Cable queues a
    # broadcast for a writer thread and returns, and a task this short exits
    # before that thread writes it -- measured in a browser: the answer was on
    # the row and the page never heard. Shutting the adapter down drains its
    # queue; nothing in this process broadcasts after it.
    ActionCable.server.pubsub.shutdown
    puts "Answered line #{maker_line.id} (#{maker_line.reply_kind}): #{maker_line.reply_words}"
  end
end
