# WRITING MODE: what the owner did with a model's draft of a paragraph of their
# own game -- kept it, edited it, or rewrote it -- kept on the same row a
# paragraph the player writes in a game they narrate is kept on. The engine
# writes the row (renderedstep/engine `Engine::revise_paragraph`);
# `Playthrough::Paragraph` says what reads it. What belongs here is why the
# columns and indexes have the shape they have.
#
# THE ENGINE'S SHAPE, TO THE BYTE. The engine opens a database before this
# migration or after it, and refuses one where it ran only partway
# (`store::PARAGRAPHS_REVISED`): the columns, the foreign key and both partial
# indexes, with their `WHERE` clauses as written here, are the facts it checks.
#
# `revision` IS NULLABLE AND NOTHING IS BACKFILLED. NULL is a paragraph the
# player wrote in a game they narrate; `kept`, `edited` and `rewritten` are the
# three writing-mode controls. A row that exists keeps meaning what it meant.
#
# `character_id` IS NULL FOR THE SCENE'S PARAGRAPH. A person's own line on a
# conversation turn (stage 2) will fill it, so one turn can hold two rows.
#
# THE UNIQUE KEY TAKES IN THE PLAYTHROUGH AND THE PERSON. An opening scene is
# shared by every game of a story, so `(scene_id, author)` would let one game's
# row stand for another's. Two partial indexes rather than one, because SQLite
# treats NULLs as distinct in a unique index: one index over `character_id`
# would not stop two paragraph rows for one scene.
class ReviseParagraphs < ActiveRecord::Migration[8.1]
  def change
    add_column :playthrough_paragraphs, :revision, :string
    add_reference :playthrough_paragraphs, :character, foreign_key: true, index: true
    remove_index :playthrough_paragraphs, [ :scene_id, :author ], unique: true
    add_index :playthrough_paragraphs, :scene_id
    add_index :playthrough_paragraphs, [ :playthrough_id, :scene_id, :author ],
              unique: true, where: "character_id IS NULL", name: "index_playthrough_paragraphs_on_paragraph"
    add_index :playthrough_paragraphs, [ :playthrough_id, :scene_id, :author, :character_id ],
              unique: true, where: "character_id IS NOT NULL", name: "index_playthrough_paragraphs_on_line"
  end
end
