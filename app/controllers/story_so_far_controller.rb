# YOUR STORY SO FAR, writing mode's page of one game: every line a model
# drafted, first by place and then by person, the owner's lines and the
# remaining drafts in full, and keep / edit / rewrite under each
# (`Playthrough::StorySoFar` reads the rows; `paragraphs/_revise` draws the
# controls). Acting on a line posts to `ParagraphsController#revise` or
# `#revise_line`, exactly as the log does, and comes back here.
#
# ONLY A GAME THAT GETS THE CONTROLS (`Playthrough::Paragraph.writing?`): one a
# model narrates and no invited player plays. Any other game has no such page,
# so it is not found -- an invited player handed the URL is shown nothing new,
# and a game the player narrates holds no model's drafts.
#
# AN OBSERVER, like the debug page: reading the story does not bind a browser
# to the game, and makes no model call.
class StorySoFarController < ApplicationController
  def show
    @playthrough = Playthrough.find(params[:playthrough_id])
    return head :not_found unless Playthrough::Paragraph.writing?(@playthrough)

    @story = Playthrough::StorySoFar.new(@playthrough)
  end
end
