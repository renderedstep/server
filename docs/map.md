# Reading the measured map

The map is an observer: it does not generate a location, play a turn, move the
party or write a row. It uses `Story::Map` and remains behind
`Playthrough::Debug.enabled?`, like the other world-building instruments.

Open `/playthroughs/:playthrough_id/map` for a game and its party marker, or
`/stories/:story_id/map` for the world without a party. The links from the game’s
debug view still reach these pages. Reload after a turn to see the new records.

## Measured plans

Rooms are rectangles at the positions and sizes stored in `Location::Box`.
Each building’s storeys share one origin, viewport and displayed scale. Floors
are shown highest first, with negative storeys below ground. An independent
room whose box is at its own origin gets a separate plan too.

Coordinates are **local**, not world geography. Two buildings need not have the
same displayed scale; their dimensions are labelled in paces. North is up within
a plan, not a claim that every building shares a compass. Unknown positions
are never filled in to make a picture.

- A gold mark is a recorded connection across a shared wall. It is drawn at the
  shared wall’s midpoint because exact physical portal positions are not stored.
  Two rooms touching does not by itself create a door.
- Stairs are marked only between positioned siblings on different storeys when
  their connection says `taking stairs`. A climbing connection stays labelled
  `climbing` in the route list, not silently renamed or given a landing.
- The party marker identifies a **room**, not a position within it.
- Dashed rooms are unwritten stubs. Danger and hazard have both visual marks and
  words in the room key.
- Room names wrap in HTML labels over the exact SVG room bounds. Their fonts
  stay readable when the drawing shrinks on a phone; cramped rooms may clamp
  the name, and the smallest omit the label rather than use microscopic text.
  Full names remain in hover titles and the key below each plan, alongside
  dimensions and ways out.

The shared `map/_floor_plan` partial also draws stored realization-lab plans;
there is no separate renderer or geometry for the lab.

## What cannot be placed

The route list includes each recorded connection once, with its travel method,
distance and time, and flags missing reverse rows or disagreement. A connection
between local planes is a route, not a measured line through a world map.

The unplaced list includes places that are not drawn as rooms, retaining any
known extents. A building can appear here because it has no position in its town
while its rooms still appear in a measured interior above. A footprint without
rooms gets a list entry, not an invented layout. Invalid parentless boxes are
also retained in this list rather than silently dropped.

## Secondary diagnostics

Expand **World graph and diagnostics — hops, not geography** for the original
hop graph, frontier and faults. A graph column means one connection further from
the party (or opening location), never a compass direction or measured distance.
“Unvisited” reads the world’s visit record, not just this playthrough.

This presentation changes no world geometry, engine behaviour or model-facing
text. Non-rectangular generation is outside its scope.
