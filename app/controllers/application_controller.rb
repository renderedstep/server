# ActionController::Base rather than ::API: this app renders ERB for the
# browser interface. Under `load_defaults 8.0` that also turns on
# `protect_from_forgery`, so every form has to go through `form_with`.
#
# `SingleStoryGuard`: with `SINGLE_STORY` set, a page of any other story is a
# 404. See `SingleStory`.
class ApplicationController < ActionController::Base
  include SingleStoryGuard

  # Where "back to the stories" goes: the list, or -- in a copy for one story
  # -- that story's start page, since the root would bounce straight back into
  # the game the link was clicked from.
  helper_method def stories_home_path = SingleStory.on? ? start_path : root_path
end
