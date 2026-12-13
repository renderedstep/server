# A COPY OF THE APP FOR ONE STORY: `SINGLE_STORY`, a deployment setting naming
# a story by its title. Set, the browser interface is that story and nothing
# else -- the root opens into it, and no page offers, shows or starts another.
# Unset, nothing here changes anything: `.on?` is false and `.stories` is every
# story.
#
# It is a setting and not a fork so that one install can be run for one story
# on its own database and at its own address while every fix still reaches it
# from the same merge.
#
# WHAT IT GATES, AND WHERE:
#
#   - the root (`PlaythroughsController#index`) redirects to the owner's latest
#     unfinished game of the story (`.open_game`), or renders its start page;
#   - the start page (`PlaythroughsController#start`, `GET /start`) is the one
#     way to start a new game of it -- the same Play form the story list has,
#     posting to the same `create`. It answers 404 when the setting is unset;
#   - every browser route that names a story or a game of one
#     (`params[:story_id]`, `params[:playthrough_id]`, a game's own page) answers
#     404 for any other story: `SingleStory::Guard`, on `ApplicationController`;
#   - the engine API lists and starts only this story (`.stories`).
#
# Nothing else is touched: the Maker panel, writing mode, the story so far and
# the debug surface (still gated on `Playthrough::Debug.enabled?`) work as they
# do without it, on this story's games.
#
# "The owner's" game is one no invited player holds (`player_id` nil), the same
# test writing mode uses (`Playthrough::Paragraph.writing?`).
#
# A title the database does not have is not an error at boot: `.story` is nil,
# `.stories` is empty, the start page says which title it looked for, and every
# story-scoped route is a 404 -- the copy is for a story it does not hold.
module SingleStory
  SETTING = "SINGLE_STORY".freeze

  def self.title = ENV[SETTING].presence&.strip

  def self.on? = title.present?

  # The story the setting names; the first made, should two share the title.
  def self.story
    return unless on?

    Story.where(title: title).order(:created_at, :id).first
  end

  # The stories this copy offers: every one, or the named one alone.
  def self.stories
    return Story.all unless on?

    Story.where(id: story&.id)
  end

  # Whether this copy may show or play `story_id`'s story.
  def self.allows?(story_id)
    return true unless on?

    story_id.present? && story&.id == story_id.to_i
  end

  # The owner's latest game of the story that has not ended, or nil.
  def self.open_game
    story&.playthroughs&.where(player_id: nil, ended_at: nil)&.order(:created_at, :id)&.last
  end
end
