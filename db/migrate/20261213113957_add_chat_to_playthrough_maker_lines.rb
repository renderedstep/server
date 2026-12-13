# THE CHAT PANEL'S HALF OF A LINE TO THE MAKER: see `Playthrough::MakerLine`.
#
#   reply_proposal    the one direction a `talk` answer proposes, drawn as
#                     "Make it so"
#   proposed_in_id    on a direction made by pressing "Make it so", the line
#                     whose answer proposed it, so the decision can point back
#                     at the talk it came out of
#   press_reply       the Maker's short acknowledgement of a press, so a press
#                     that asked for something (an undo) is seen to be done
#   press_replied_at  when it came
#
# NO FOREIGN KEY on `proposed_in_id`, for the reason the table has none: see
# `CreatePlaythroughMakerLines`.
class AddChatToPlaythroughMakerLines < ActiveRecord::Migration[8.1]
  def change
    change_table :playthrough_maker_lines, bulk: true do |t|
      t.text :reply_proposal
      t.integer :proposed_in_id
      t.text :press_reply
      t.datetime :press_replied_at
    end
  end
end
