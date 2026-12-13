# A LINE TO THE MAKER, kept beside the game it was typed in: see
# `Playthrough::MakerLine`.
#
# NO FOREIGN KEY, ON PURPOSE. The engine opens a database at a newer schema
# only when nothing it reads or writes has changed shape, and a foreign key
# INTO a table it touches (`playthroughs`, `scenes`) is a change to that table's
# shape as it sees it. So `playthrough_id` and `scene_id` are plain integers, as
# `refused_lines`' are, and the engine is not asked to change for a table it
# never reads; `Playthrough#maker_lines` takes the rows with the game.
class CreatePlaythroughMakerLines < ActiveRecord::Migration[8.1]
  def change
    create_table :playthrough_maker_lines do |t|
      t.integer :playthrough_id, null: false
      t.integer :scene_id
      t.string :request_token, null: false
      t.text :text, null: false
      t.string :channel, null: false, default: "direction"
      t.string :status, null: false, default: "pending"
      t.string :reply_kind
      t.text :reply_words
      t.text :reply_quote
      t.datetime :answered_at
      t.string :press
      t.datetime :pressed_at
      t.timestamps
    end
    add_index :playthrough_maker_lines, [ :playthrough_id, :request_token, :text ], unique: true,
                                                                                  name: "index_playthrough_maker_lines_on_submission"
  end
end
