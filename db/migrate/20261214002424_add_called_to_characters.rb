# WHAT THE PLAYER CALLS A PERSON, besides their fullname and nickname: Ida
# Marsh calls Annis Marsh "mother", so "say hello to your mother" is Annis.
# A JSON array of strings, set by a world file's `called:` (`Character#called`).
#
# THE TYPE IS THE ENGINE'S, EXACTLY. The Rust engine opens a database newer
# than it is written against only when every table it reads has the shape it
# expects, and it lists this column among the optional ones as `text`,
# nullable, with no default (renderedstep/engine#109, `store::OPTIONAL_COLUMNS`).
# A `json` column, a `NOT NULL` or a default would be a shape difference, and
# the engine would refuse every turn. So nothing is backfilled: null is no
# names, which is what every person had before.
class AddCalledToCharacters < ActiveRecord::Migration[8.1]
  def change
    add_column :characters, :called, :text
  end
end
