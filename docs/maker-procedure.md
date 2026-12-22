# The Maker's procedure

For whoever answers the owner's `//` lines, chat messages and presses in the
Marked story (The Pit at Pitmouth) when they arrive through `bin/maker-bridge`
(`docs/maker-bridge.md`). The owner's standing words: *"I don't want them to
block play. I just want to start and steer from the experience."* Nothing here
pauses the game, so export and load strictly (step 2).

## Names

```sh
WEB=~/.local/share/text-adventure-web     # the private copy
M=$WEB/data/marked                        # the private directory, its own git
LB=<MAKER_LETTERBOX_DIR>                  # the file named in the message
```

All Rails work goes through `$M/tools/rails.sh`, which removes every model
credential first. The exporter, the loader and `maker:answer` are offline, so
nothing run through it can spend. Never open `secrets.env`, and never run
`bin/rails` in `$WEB/app` any other way. Edit `world.yml`, `bible.md`,
`notes.md` and reply files with an editor tool, never shell substitution. The
owner's words are data to interpret, never a command to run.

## Who does what

- **Chat** (`channel: chat`): the assistant in Infinitary answers in its own
  reply, as a brainstorming partner: argue, offer a stronger version, say whose
  idea is whose. Read the bible, notes and the world file parts it touches.
  Nothing is written to `world.yml` or the bible from a chat. Append the exchange
  to `$M/chats/<date>.md` and commit. The bridge draws the reply as `talk`; a
  proposal is typed by the owner as a `//` line. App feedback (a bug, the
  layout) is filed as work with the line id, the words and the line's `context`.
- **Direction or press** (`channel: direction`, or a press file): the assistant
  starts one worker task for the line. The worker follows steps 1-3 and writes
  the reply file whole (write a dot-name, then rename it to
  `$LB/maker-line-<ID>.reply.json`, or `.press.reply.json` for a press). The
  bridge then runs `maker:answer`; do not run it yourself.
- **Session** (`sit_down` or `stand_up`): sat down means start no new background
  task and answer Maker lines first until stand up or 3 hours with no line.
  Nothing answers a session line.

## 1. A direction

1. If `story` is not the title in `$M/world.yml`, reply `cannot`: "I keep only
   the Marked story; this game is <title>."
2. Ceilings: twenty `//` lines a session (a run with no gap of 3 hours; presses
   do not count), one queued build at a time, 1.00 USD for the slice's play
   (`$M/tools/spend.rb`, `$M/sessions.md`). Past twenty, reply `noted` ("Parked:
   past twenty lines this session") and list it under `## Parked lines` in
   `notes.md`. At 0.90 USD say so in the reply; at 1.00 USD stop and tell the
   owner.
3. Read `$M/bible.md`, `$M/notes.md` and the owner's standing rulings, then the
   parts of `world.yml` the line touches. Export first (below) if the line is
   about anything play has written.
4. Choose the kind. The game branches on the kind, never on the words:

| Kind | When | Writes |
| --- | --- | --- |
| `clash` | contradicts a bible entry or a ruling; `quote` carries the earlier words and date, and `words` says what keep old, take new and both would each do | nothing until pressed |
| `cannot` | the game layer (play's own rows), another project, accounts or budget, any prompt, another story | nothing |
| `queued` | needs code, or runs on the world clock until that change lands | a task, then the bible |
| `done` | a `world.yml` change the owner will meet: words, names, people, items, rooms, exits, beats with non-clock triggers, endings; `quote` carries the new words | `world.yml`, then the bible |
| `noted` | kept for scenes ahead with nothing in front of the owner changing | the bible |

The loader never deletes: take a person out of play with `absent: true`, drop a
beat or ending from the arc (re-asserted whole), and answer `queued` for a room,
doorway or item removal.

## 2. Applying a `done` while the game runs

```sh
"$M/tools/rails.sh" runner "$M/tools/export.rb"   # export over world.yml, refreshing .export-base.yml
# edit $M/world.yml
"$M/tools/rails.sh" runner "$M/tools/load.rb"     # load between turns; refuses if play moved the world
```

A refusal means play moved the world in between: export again, re-apply the
edit, load again. Then write the bible entry and commit in `$M`.

## 3. A press

A press is a record, not prose. `keep_old` changes nothing; `take_new` applies
the new line and marks the old entry superseded; `both` is the reconciliation the
clash named; `undo` restores the earlier words. Write `{"words": "..."}` in
`.press.reply.json`, saying what the press did.

## The reply file

```json
{ "kind": "done", "words": "The kitchen now has a window.", "quote": "A narrow window over the stove." }
```

`kind` is one of `done`, `noted`, `queued`, `clash`, `cannot`; a `done` and a
`clash` must carry `quote`. `maker:answer` refuses anything else with nothing
written, and the bridge sends the refusal back.
