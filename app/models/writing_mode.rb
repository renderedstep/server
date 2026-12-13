# WHETHER THIS COPY OFFERS THE GAME THE PLAYER NARRATES: `WRITING_MODE`, a
# deployment setting read the way `SINGLE_STORY` is (`SingleStory`). Unset, or
# anything but `off`, nothing here changes anything: `.on?` is true and Play
# offers both ways a game is told (`Playthrough::MODES`). `off` takes the
# second one away, so a copy plays as the story and the Maker and nothing else.
#
# The owner's words, on the one story's copy: *"Remove the game acts and I
# write mode"* -- the radio at Play that starts a game in `player_narrates`.
#
# WHAT `off` GATES, AND WHERE:
#
#   - the Play form (`playthroughs/_story`, on the story list and the start
#     page) has no mode choice; it starts a narrated game, as an older form
#     with no `mode` always did;
#   - `PlaythroughsController#create` answers 404 to a request for a
#     `player_narrates` game, the way `SingleStoryGuard` answers one for
#     another story: a game this copy does not start is a page it does not have;
#   - the "Start a new playthrough" button at a game's end asks for a narrated
#     game whatever the ended game was.
#
# NOTHING ELSE IS TOUCHED. Nothing is deleted or migrated, and a stored game
# the player narrates is left as it is -- it still opens and plays with its own
# controls, because the setting decides what a new game may be, not what an old
# one was. Revising a model's draft and the story so far
# (`Playthrough::Paragraph.writing?`) belong to narrated games and stay; the
# Maker, the engine and every model-facing word are unchanged.
module WritingMode
  SETTING = "WRITING_MODE".freeze
  OFF = "off".freeze

  def self.value = ENV[SETTING].presence&.strip

  def self.on? = value&.downcase != OFF

  # The ways this copy will start a game.
  def self.modes = on? ? Playthrough::MODES : %w[narrated]
end
