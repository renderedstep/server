# Answering the Maker from Infinitary

`bin/maker-bridge` (`lib/maker_bridge.rb` has the rules) hands the Maker's
letterbox to Infinitary's assistant and carries the answers back. The game does
not change: it keeps writing `maker-line-<ID>.json` files to `MAKER_LETTERBOX_DIR`
and drawing whatever `rake maker:answer` records.

```
game -> maker-line-N.json -> bridge -> pocket-relay say -> Infinitary
chat:       relay record (the assistant's reply) -> bridge writes reply.json -> maker:answer
direction:  worker task edits the private world, writes reply.json         -> bridge runs maker:answer
```

- A line or a press goes as the owner's own words (`say`), headed by its id, door,
  room and place and the file's path. Only the owner can type into this game.
  Sit down and stand up go as notes. The relay saves each message before it
  returns, so nothing is lost while Infinitary is closed.
- A chat message is answered with the assistant's reply, drawn as `talk`, however
  late it comes (the relay follows for six hours). A message the relay gave up on
  is answered in the bridge's own words rather than left waiting.
- A direction or press is answered by a worker task following
  `docs/maker-procedure.md`. It writes `maker-line-<ID>.reply.json` whole; the
  bridge runs `maker:answer` on it. A refusal goes back as a note, once per
  version of the file.
- Sit down holds other work by advice only: the note says what to hold, and the
  bridge sends a stand-up note after 3 hours with no line.

## Install

Needs `pocket-relay` running with `marked` in `POCKET_RELAY_SAY_APPS`, and the
private copy's `tools/rails.sh` (it runs `maker:answer` with no model key).

1. Choose a new, empty folder for the letterbox. Wait until every open line in the
   old one is answered; whatever answered them reads only the old folder.
2. Point `MAKER_LETTERBOX_DIR` in the private copy's `deploy.env` at the new
   folder and restart the private copy.
3. Install `deploy/local/maker-bridge.service` (its header says how) and start it.
4. Send a chat message in the Maker pane and check the answer shows under it.

To go back, undo steps 3 and 2.

`bin/maker-bridge --once` runs one pass. Settings are the variables at the top of
the script.
