# WHAT THE OWNER'S SCREEN SAID WHEN A LINE WAS SENT FROM THE MAKER PANE.
#
# The pane took over from pocket-kit's feedback button where the Maker is on
# (`Playthrough::MakerLine.paned?`): one place to type, and the Maker answers
# story talk and app bugs alike. A note about the app is only half a note
# without the screen it was about, so every message from the pane carries what
# the button's did -- the device block and the session replay -- and the line
# keeps it (`context`) and posts it under the letterbox file's `context` key.
#
# POCKET-KIT'S OWN, BOTH ENDS. The page fills the form from
# `PocketKit.describeDevice()` and `PocketKit.replayEvents()`, the browser
# core's two calls the button's own Stimulus controller uses
# (`maker_panel_controller.js`); here each device value is kept only if it
# passes `PocketKit::Feedback.device`'s pattern, and the replay is checked and
# saved by `PocketKit::Replay.store`, exactly as the button's endpoint does. So
# nothing here re-decides what a device field may hold or what a replay is.
#
# THE REPLAY IS NAMED, NOT CARRIED: its id, the file pocket-kit saved it to,
# how many events, and the viewer's path (which answers this machine only).
# It is pocket-kit's file, so it expires on pocket-kit's schedule
# (`replay.max_age`); a line outlives it, and then names a file that is gone.
# There is a replay only where pocket-kit records one -- its replay tag is in
# the page only while feedback or page errors could send (the initializer) --
# and none is not an error: the line is sent without it.
#
# Nil when the page sent nothing at all (no script, or a resend from another
# door), so a line that came any other way keeps a null `context`.
class Playthrough::MakerLine::Context
  # `params` is the request's; `viewer` turns a saved replay's id into the
  # path its viewer answers at, or is nil where there is no route to it.
  def self.from(params, viewer: nil)
    context = PocketKit::Feedback.device(params[:device]).transform_keys(&:to_s)
    replay = PocketKit::Replay.store(params[:replay]) if PocketKit::Replay.enabled?
    if replay
      context["replay"] = { "id" => replay[:id], "path" => replay[:path], "events" => replay[:events],
                            "viewer" => viewer&.call(replay[:id]) }
    end
    context.presence
  end
end
