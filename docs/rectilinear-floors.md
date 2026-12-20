# Rectilinear room floors

The engine owns exact floor geometry, layout templates and doorway selection.
`Location::FloorShape` is an immutable Ruby reader of that engine geometry,
not another polygon implementation.

## Stored contract

`locations.floor_shape` is nullable JSON. Missing/null retains the old rectangle,
requests and random draws. An explicit four-vertex rectangle also keeps rectangular
wording and placement draws. A nonrectangular room carries, for example:

```json
{"version":1,"type":"orthogonal_polygon","vertices":[[0,0],[8,0],[8,3],[4,3],[4,8],[0,8]]}
```

These are integer local paces: origin at the north-west corner of the tight enclosing
bounds, x east, y south, implicit closing edge. The ring is simple, connected,
hole-free, orthogonal and clockwise in this frame, beginning at its northernmost,
then westernmost vertex. There are 4–128 vertices with no redundant collinear
vertices. Bounds still live in `x`, `y`, `z`, `width`, `depth`; they are not all
occupied floor. This L occupies 44 square paces within an 8×8 envelope.
Unsupported versions/types, unknown fields, malformed JSON and invalid rings fail
closed. The map lists invalid rooms rather than substituting rectangles.

## Opt-in and retention

`stories.layout_profile` is nullable and defaults to off. The only enabled profile
is `rectilinear_v1`, explicitly selected on a story or as the world document's
`layout_profile`. It affects fresh engine layouts only; existing children prevent
relayout. No update step opts stories in, backfills outlines or rewrites rooms.

Seeds accept exact `floor_shape` data and validate occupied placement and overlap.
Export, snapshots and forks retain it. A shaped dungeon floor retains its entire
partition, including rectangular siblings, doors, guards and supplies, instead of
rerolling a recipe under the fork's new IDs. Unshaped floor recipes retain their
previous export/load behavior. Existing checked-in playable worlds remain off.

`bin/update` applies the nullable migration and the registered, reporting-only
`RectilinearFloors` check. Doctor findings are manual-only; diagnostic reads can
inspect corruption that gameplay rejects. Rollback refuses while any non-null
outline exists. Keep the migration and its compatible engine pin together; older
engines must not silently play occupied recesses as rectangular floor.

## Measured plans and wording

The map and stored realization-lab plans share the outline renderer. They draw
occupied boundaries, doors centred on the engine-selected actual shared segment,
and labels supported inside occupied floor. Shaped stairs are marked at occupied
overlap anchors, explicitly **not recorded landing positions**. No overlap means
no invented stair marker.

The writer receives the exact survey and selected door segments. The turn narrator
receives the approved short shape/storey/ways-out description, without coordinate
surveys or viewpoint claims. Shape facts change individual request identity, not
the global narrator instruction digest. Arrival/revisit instructions are unchanged.
This feature adds no facing, visibility, discovery, collision, pathfinding or cover.

## Offline checks

`test/models/location/floor_shape_test.rb`, `test/lib/world_seed/rectilinear_test.rb`
and the map/lab tests exercise the worked L, invalid data, placement, doors,
stairs, persistence and the two prompt audiences. `test/lib/rectilinear_sweep_test.rb`
walks the stored `test/fixtures/files/rectilinear/walk.yml` through the real Rust
turn loop on a scratch database. It is a server-schema integration walk, separate
from the canonical script/golden set vendored byte-for-byte from the engine pin.

Run the full server checks in `AGENTS.md`, `bin/rails engine:vendored`, and the
offline `bin/rails eval:prompt_digest`. None requires a paid model call.
