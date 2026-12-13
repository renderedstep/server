# THE 404 FOR EVERY OTHER STORY, when `SINGLE_STORY` is set: a browser route
# that names a story (`params[:story_id]`) or a game of one
# (`params[:playthrough_id]`, or a game's own page) answers not found unless
# it is the named story's. `SingleStory`'s header has the setting; this is only
# where it is enforced, once, ahead of every controller's own lookup -- so no
# controller has to remember it and a new nested route is covered on the day it
# is drawn.
#
# A not-found rather than a redirect: the copy holds one story, and a page of
# another is a page this copy does not have.
module SingleStoryGuard
  extend ActiveSupport::Concern

  included do
    before_action :keep_to_the_single_story, if: -> { SingleStory.on? }
  end

  private

  def keep_to_the_single_story
    story_id = params[:story_id] || story_id_of_the_game_named
    return if story_id.nil? || SingleStory.allows?(story_id)

    raise ActionController::RoutingError, "Not Found"
  end

  def story_id_of_the_game_named
    game_id = params[:playthrough_id] || (params[:id] if controller_name == "playthroughs")
    return if game_id.nil?

    Playthrough.where(id: game_id).pick(:story_id) || raise(ActiveRecord::RecordNotFound)
  end
end
