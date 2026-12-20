# HERE IS MY PARAGRAPH, in a game the player narrates: the player's words for a
# turn the game chose, handed to `Playthrough::Session#write_paragraph!`, which
# keeps them beside the turn and checks them against its facts. Nothing here
# decides anything: a scene the game did not choose, or a game told another
# way, is the engine's refusal, said back in its words. Writing costs no model
# call, so nothing is enqueued -- the page is drawn again with the paragraph
# and its note in the log.
#
# THESE WORDS ARE MINE NOW, in writing mode (`#revise`): the owner keeps, edits
# or rewrites a model's draft of one paragraph of their own game, handed to
# `Playthrough::Session#revise_paragraph!` the same way. A game an invited
# player plays, a scene with no model's draft and an empty box are the
# engine's refusals, said back in its words.
#
# AND WHAT EACH PERSON SAID (`#revise_line`): on a conversation turn, the
# person's own answer kept, edited or rewritten as a line of its own, handed to
# `Playthrough::Session#revise_line!`. A person who gave no answer a model
# wrote in that scene of this game is the engine's `no_draft`, said back the
# same way -- the engine, not this controller, decides who answered.
#
# FROM THE LOG OR FROM THE STORY SO FAR: both pages draw the same controls
# (`paragraphs/_revise`) and post here, and the owner is sent back to the page
# they acted on (`#back_to`). Every play page open on the game is sent the
# changed log over the cable (`NarrationJob.redraw`), so a second device does
# not keep the old words until its next turn.
class ParagraphsController < ApplicationController
  def create
    playthrough = Playthrough.find(params[:playthrough_id])
    scene = playthrough.story.scenes.find(params[:scene_id])
    Playthrough::Session.new(playthrough).write_paragraph!(scene, params[:text])
    NarrationJob.redraw(playthrough.reload)
    redirect_to playthrough_path(playthrough, anchor: "bottom"), status: :see_other
  rescue Playthrough::RustEngine::EngineError => e
    redirect_to playthrough_path(playthrough, anchor: "bottom"), status: :see_other, alert: "That paragraph was not kept: #{Playthrough::Paragraph.refusal(e)}."
  end

  def revise
    playthrough = Playthrough.find(params[:playthrough_id])
    scene = playthrough.story.scenes.find(params[:scene_id])
    Playthrough::Session.new(playthrough).revise_paragraph!(scene, params[:revision], params[:text])
    NarrationJob.redraw(playthrough.reload)
    redirect_to back_to(playthrough, helpers.dom_id(scene, :paragraph)), status: :see_other
  rescue Playthrough::RustEngine::EngineError => e
    redirect_to back_to(playthrough, helpers.dom_id(scene, :paragraph)), status: :see_other,
                                                                         alert: "Those words were not kept: #{Playthrough::Paragraph.refusal(e)}."
  end

  def revise_line
    playthrough = Playthrough.find(params[:playthrough_id])
    scene = playthrough.story.scenes.find(params[:scene_id])
    character = Character.find(params[:character_id])
    Playthrough::Session.new(playthrough).revise_line!(scene, character, params[:revision], params[:text])
    NarrationJob.redraw(playthrough.reload)
    redirect_to back_to(playthrough, helpers.dom_id(scene, :"line_#{character.id}")), status: :see_other
  rescue Playthrough::RustEngine::EngineError => e
    redirect_to back_to(playthrough, helpers.dom_id(scene, :"line_#{character.id}")), status: :see_other,
                                                                                        alert: "Those words were not kept: #{Playthrough::Paragraph.refusal(e)}."
  end

  private

  # WHERE THE OWNER ACTED ON THE LINE, at the line's controls: the story so far
  # when the form says it stood there (`from=story_so_far`,
  # `StorySoFarController`), the log otherwise. A closed choice, never a URL
  # the request supplies.
  def back_to(playthrough, anchor)
    if params[:from] == "story_so_far"
      playthrough_story_so_far_path(playthrough, anchor: anchor)
    else
      playthrough_path(playthrough, anchor: anchor)
    end
  end
end
