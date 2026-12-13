# WHAT THE OWNER'S SCREEN SAID WHEN A LINE WAS SENT FROM THE MAKER PANE: see
# `Playthrough::MakerLine::Context`. The device block pocket-kit's feedback
# button used to send (sizes, colour scheme, home-screen app) and the session
# replay saved with it, kept on the line so an app bug or a note about the
# page reaches the Maker with what was on screen. Null on a line that came
# through any other door.
class AddContextToPlaythroughMakerLines < ActiveRecord::Migration[8.1]
  def change
    add_column :playthrough_maker_lines, :context, :json
  end
end
