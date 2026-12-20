# Recorded room viewpoints

`walls_v1` is an explicit **new-game opt-in**, independent of rectangular or
[rectilinear floors](rectilinear-floors.md). Nothing enables it by default.
The engine owns cells, facing, exact sightlines, observations and movement.
Rails persists and displays its answers; no model chooses any of them.

## Enable a world

A world document may add:

```yaml
story:
  perception_profile: walls_v1
  starting_stance:
    room: The Crooked Hall
    x: 7
    y: 1
    heading: west
```

Use the opening room's name and an occupied cell in its recorded coordinate
plane. The engine validates the heading and floor. Omit `starting_stance` to
start with unknown placement, not a guessed centre. Physical doorway entry
establishes a stance facing inward; unsupported floors and stairs can leave
placement unknown. The worked world is `test/fixtures/files/perception/world.yml`.

The corresponding story columns are `perception_profile` (nullable string) and
`starting_stance` (nullable JSON, with a numeric room ID in the database). Seed
export and generation snapshots use the room's natural name, so a story fork
binds it to the new world's room ID. Removing the keys on re-seed clears settings
for future games only. Existing playthroughs never read a changed world profile.

Production starts through `Playthrough::Session.begin!` use `Engine::start_in`
for either opted-in mode. Rails-created staged games ask the engine's pure
initializer after their opening snapshots. Neither path runs on restore or
package import.

## Play

- `/look` keeps facing; `/look around` turns halfway around and looks.
- `/turn left`, `/turn right`, `/turn around` change recorded heading.
- `/step ahead`, `/step left`, `/step right`, `/step back` move one occupied cell
  without changing heading.
- `/approach <known target>` follows the engine's deterministic floor-valid route.
- A listed exit remains usable even when never seen and omitted from narration.

Ahead and sides are in view; walls and corners block sight. Behind requires a
turn. Remembered observations are snapshots, not reads of hidden live state.
All narrator paths use the engine's shared view, suppressing unsafe saved room
prose rather than rewriting it. This does not guarantee that a model will never
misdescribe visible items; the held-item narration follow-up remains separate.
Lighting, furniture occlusion, windows, sound and combat rules are unchanged.

Opted-in game maps draw the engine's exact one-pace doorway apertures. Legacy
and world-only maps retain their historical symbols. Maps do not become fog-of-war.

## Persistence and rollout

`playthroughs.perception_profile` and `playthroughs.perception_state` are nullable;
absence remains legacy even in a world that later opts in. State contains the
player's stance, people positions, observation snapshots and event-time receipts.
The engine journals movement/entry with the action transaction; the host treats
`perception_move` and `perception_entry` as committed effects requiring recovery.
A retry cannot apply the movement twice.

Checkpoints copy both raw columns alongside existing game records. Command
journals remain on retained turn rows, including branches left behind.
Restore writes the raw values back, never initializes them, and refuses an
incomplete or different-profile checkpoint. Old legacy payloads stay readable
and new legacy checkpoints keep their old shape. `Playthrough::SqlitePackage`
copies the complete playthrough row and journals into an independent database;
playing that copy does not change the source. This is distinct from `Story::Fork`,
which copies a world's beginning, not a running game's progress.

Run the normal `bin/update`: its migration adds only nullable columns, rebuilds
the pinned engine, and its registered `room_perception` step reports malformed
recorded state for manual attention. It never backfills stance, enables profiles,
rewrites descriptions or calls a model. The doctor likewise never repairs a
missing position.

The free host tests cover the stored real-engine walk, interrupted-action retry,
checkpoint restore, independent package copies, seed/fork binding, exact map
apertures and hidden-item request invariance. Engine-owned sweep scripts and
goldens remain unchanged. `rake eval:prompt_digest` retains the pre-pin legacy
corpus identity; this stage changes no model-facing wording and makes no paid calls.
