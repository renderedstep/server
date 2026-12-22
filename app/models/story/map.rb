# THE WORLD, MEASURED FIRST. Rooms are drawn at their recorded positions and
# extents, one local plane at a time. An independent room gets its own plan;
# a building's storeys share one viewport and scale. Places without a position
# stay in a list, and connections between planes are routes, never invented
# geography. The hop graph remains a secondary diagnostic view.
#
# WHY IT EXISTS: *"coordinates come before pictures"*. Slice 1 gave a place a
# footprint and a room a box (`Location::Box`), and the moment there are numbers
# there has to be something that shows them, because the fault this programme
# keeps hitting is not a wrong number -- it is a SHAPE nobody looked at. The
# scout's example is the one to keep in mind: The Iron Gate Descends dead-ends,
# and a picture of its graph would have shown that at a glance as *every
# unexplored edge leading up and out*. So the frontier is marked here as loudly
# as anything on the page, and the counts beside it are the answer to "how much
# of this world can still be walked into".
#
# A READER AND NOTHING ELSE, and that is the rule rather than the habit --
# `Playthrough::Debug`'s rule, for its reason. Nothing here asks a model
# anything, writes a row, calls `Story#catch_up_world!` or advances a
# playthrough: looking at a world must not move it. `test/models/story/map_test.rb`
# pins that with a table-wide before/after snapshot.
#
# NO GRAPH LAYOUT IS STORED, AND NO DIE IS THROWN. Where a node lands is a function of
# the records alone -- a breadth-first walk out from where the party is standing,
# in id order at every step -- so the same world draws the same picture in any
# process, after any restart, for ever, and it needs neither a column to keep it
# in nor a seed from `Roll` to reproduce it. That is the whole reason the layout
# is layered rather than force-directed: a spring layout would need iteration
# counts, a stored seed and a tolerance, and would still move a node when a
# stub was born three rooms away.
#
# WHAT THE GRAPH'S COLUMNS MEAN, and it is the one thing to read off it before
# anything else: a column is HOPS FROM WHERE YOU ARE STANDING. So the frontier
# of a world is its right-hand edge, an exit nobody has taken is a dashed line,
# and a world that has run out of anywhere to go has nothing past the column the
# party is in. A story with no playthrough is walked from `Story#opening_location`
# instead, which is where a game would start.
#
# PLACES NOTHING LEADS TO STILL GET DRAWN. A world graph is not always one piece:
# a place that contains rooms (the captain's second ruling of 2026-09-06) has no
# doorway of its own, and a badly seeded world can leave a room hanging. Each
# component is walked from its own lowest-numbered place and laid out in a BAND
# below the one before it, so two components can never be drawn on top of each
# other and a place standing on its own is visibly standing on its own.
#
# WHAT "FRONTIER" MEANS HERE, said out loud because the records cannot say more:
# `locations.last_protagonist_visit` is a column on the WORLD, not on a game, so
# an unvisited place is one NOBODY has walked into in any playthrough of this
# story. Every stub is one by construction -- walking into a stub is what
# realizes it. An edge is on the frontier when either end is unvisited, which is
# the honest reading of "an exit not yet taken" from records that never recorded
# a crossing. World-wide is the right question for a map of the world; it is the
# wrong one for an arrival, which asks whether THIS game has been here
# -- its own scene chain, `Location#last_visit_in` -- and never reads this column.
#
# THE GEOMETRY IS `Location::Box`'s, AND IS NOT RE-DERIVED. Every position and
# extent on this page comes off a box; what this class adds is the pixels, which
# is drawing rather than geometry. WHERE A DOOR GOES on a wall two rooms share
# was the one exception, and it is one no longer: `#shared_wall` moved onto
# `Location::Box` in slice 3, exactly as this header said it would when
# something in the engine needed it -- `Location::Plan` has to name the wall a
# door is in before it can tell a model about it. `#doorway_between` calls it
# and turns the answer into pixels, which is this class's whole job.
#
# WHY IT IS NOT ON THE PLAY PAGE. The reading experience is a stage of its own
# (`ta-api-iface`) and this is an instrument, not a scene: it is reached the way
# `DebugController` is reached, behind `Playthrough::Debug.enabled?`, and it is
# as dense as it likes because nothing a player reads shares a stylesheet with
# it.
class Story::Map
  # --- how big the picture is, in pixels ------------------------------------
  #
  # Named here rather than in the view because the view emits markup and does no
  # arithmetic: every coordinate on the page is computed in this file, so a node
  # and the edge that reaches it cannot disagree about where it is.

  # One node's box. Wide enough for a place name at the debug page's font --
  # thirty-odd characters, which is what it takes to tell "Grenn's Boarding
  # House hallway" from "Grenn's Boarding House, Room 3" -- and tall enough for
  # the marks line under it.
  NODE_WIDTH = 216
  NODE_HEIGHT = 46

  # The grid a node lands on. A column is one hop out; a row is one node within
  # that hop. Both are larger than the node itself, which is what leaves the
  # gutters an edge is drawn through.
  COLUMN_STEP = 280
  ROW_STEP = 74

  # The blank border around everything, so a node on the outside edge is not cut
  # in half by the viewBox.
  MARGIN = 24

  # HOW BIG A PACE IS DRAWN. `Location::Box`'s unit is the pace and the engine
  # owns what it means in metres (`Location::Box::METRES_PER_PACE`); this is the
  # only place it becomes a number of pixels.
  PACE = 11

  # A DOOR'S WIDTH ON A SHARED WALL, in paces, and it is drawn at the middle of
  # whatever the two rooms actually share. A door is not a modelled thing -- the
  # record is a `LocationConnection`, which says two rooms are walkable and says
  # nothing about where the gap in the wall is -- so this is the picture
  # admitting it draws the connection at the centre of the wall because it has
  # nowhere better to put it.
  DOOR_PACES = 2

  # ONE PLACE ON THE GRAPH, and everything the picture says about it.
  #
  # `column` and `row` are the grid; `cx` and `cy` are the middle of the node in
  # the drawing. Both are here because the grid is what a test asserts and the
  # pixels are what the view emits.
  Node = Data.define(:location, :column, :row, :cx, :cy, :people, :things, :rooms, :here, :visited) do
    def name = location.name
    def stub? = location.stub?
    def realized? = !location.stub?
    def dangerous? = location.dangerous?
    def hazardous? = location.hazardous?
    def interior? = location.interior?
    def box = location.box
    def floor_error
      location.floor_region
      nil
    rescue Location::FloorShape::Invalid => e
      e.message
    end

    # NOT WALKED INTO BY ANYBODY, which is what puts it on the frontier. See the
    # class header for why this is a fact about the world rather than about one
    # game.
    def frontier? = !visited

    def x = cx - (NODE_WIDTH / 2.0)
    def y = cy - (NODE_HEIGHT / 2.0)
  end

  # ONE DOORWAY, as one line rather than as the two rows the table holds.
  #
  # `back` is the row for the other direction, and it is nil when the table
  # holds only one of the pair. That is an ASYMMETRY IN THE RECORDS and not a
  # one-way exit: one-way exits are unsupported and deliberately deferred
  # (`LocationConnection`'s header), so a single row is something to look at.
  Edge = Data.define(:from, :to, :out, :back, :frontier) do
    def one_sided? = back.nil?
    def frontier? = frontier
    def hazardous? = out.hazardous? || back&.hazardous? || false
    def stairs? = out.travel_method == "taking stairs"

    # WHAT EACH DIRECTION OF THIS DOORWAY COSTS, NAMED BY THE WAY IT IS WALKED.
    # A hazard written on one row is ONE-WAY BY CONSTRUCTION
    # (`LocationConnection`'s header): the drop through the hatch hurts and the
    # climb back out does not. One line collapses two rows, so the line has to
    # say which of the two the toll is on or the picture loses the mechanic.
    def hazard_readings
      [ out, back ].compact.select(&:hazardous?).map do |row|
        near, far = row.location_id == from.location.id ? [ from, to ] : [ to, from ]
        "hazard: #{row.hazard} going #{near.name} -> #{far.name}"
      end
    end

    # The two rows disagreeing about how far it is or how you get there. Written
    # in both directions from one answer, so they should never differ.
    def directions_disagree?
      return false if back.nil?

      out.distance != back.distance || out.travel_method != back.travel_method
    end

    def x1 = from.cx
    def y1 = from.cy
    def x2 = to.cx
    def y2 = to.cy
    def mid_x = (x1 + x2) / 2.0
    def mid_y = (y1 + y2) / 2.0

    # What a reader gets on hover, without a line of JavaScript: SVG draws a
    # `<title>` as a tooltip on its own.
    def reading
      parts = [ "#{from.name} <-> #{to.name}", out.distance.to_s, out.travel_method.to_s, out.time_to_travel.to_s ]
      parts.concat(hazard_readings)
      parts << "only one row in the table" if one_sided?
      parts << "the two rows disagree" if directions_disagree?
      parts << "nobody has walked this" if frontier?
      parts.reject(&:blank?).join(" - ")
    end
  end

  # ONE ROOM ON A FLOOR PLAN: its node, its box, and the rectangle it is drawn
  # as. The rectangle is `PACE` pixels to the pace, so a plan is to scale and two
  # rooms that share a wall are drawn sharing it.
  #
  # `box` IS THE RECORD'S AND `plan_box` IS THE PICTURE'S, and they differ by the
  # plan's origin -- which is not zero the moment a room sits at a negative x or
  # y, a position `Location` permits. Every pixel on the plan is derived from
  # `plan_box` and nothing is derived from `box`, so the rectangle and the door
  # on its wall cannot be drawn in two different frames.
  # `#name` AND THE FOUR PREDICATES ARE THE PARTIAL'S WHOLE CONTRACT, and that
  # is deliberate rather than tidiness: `app/views/map/_floor_plan.html.erb`
  # asks a ROOM what it is and never reaches through to `node`, so a caller with
  # no `Location` row to wrap -- `Lab::Realization::Plan`, drawing a building
  # out of a stored bench row whose world was rolled back -- can hand over a
  # stand-in carrying these five answers and get the same drawing. One renderer
  # for both, which is the rule this file's header sets for geometry and which
  # holds just as well for pixels.
  Room = Data.define(:node, :box, :plan_box, :x, :y, :width, :height, :region) do
    # Region is already in the drawing's frame; the box remains its envelope.
    # The optional member keeps existing rectangular lab records unchanged.
    def initialize(region: nil, **attributes) = super
    def outline = region&.outline&.map { |px, py| "#{px * PACE},#{py * PACE}" }&.join(" ")
    # Keep the room anchor clear for party/whole-overlap stair marks when
    # another occupied band can support the label. Never move the marker or
    # the label into a recess merely to make the drawing fit.
    def label_band
      region.bands.reject { |band| band.contains?(region.anchor) || band.width * PACE < 42 || band.depth * PACE < 40 }
            .min_by { |band| [ -band.width * band.depth, band.y, band.x ] } || region.label_box
    end
    def label_x = region ? label_band.x * PACE : x
    def label_y = region ? label_band.y * PACE : y
    def label_width = region ? label_band.width * PACE : width
    def label_height = region ? label_band.depth * PACE : height
    def label_size = region ? "#{region.area} sq" : "#{box.width} × #{box.depth}"
    def dimensions = region ? "#{region.label || "rectangular"}, #{region.area} square paces" : "#{label_size} paces"

    def name = node.name
    def stub? = node.stub?
    def here? = node.here
    def dangerous? = node.dangerous?
    def hazardous? = node.hazardous?

    # Label and marker anchors in the same drawing frame. Stairs sit near the
    # top of the room, leaving its centre free for wrapping HTML labels.
    def centre_x = region ? (region.anchor.x + 0.5) * PACE : x + (width / 2.0)
    def centre_y = region ? (region.anchor.y + 0.5) * PACE : y + (height / 2.0)
    def party_x = region ? centre_x : x + [ width / 2.0, 8 ].min
    def party_y = region ? centre_y : y + [ height / 2.0, 8 ].min
    def stair_y = region ? centre_y : y + [ height / 2.0, 12 ].min
    def label_fits? = label_width >= 42 && label_height >= 40

    # WHAT A READER GETS ON HOVER, `Edge#reading`'s shape and its reason: SVG
    # draws a `<title>` as a tooltip with no JavaScript, so it is the one place
    # a rectangle can say more than its own outline. Danger and hazard are on it
    # because a colour says THAT a room costs something and cannot say what --
    # and a plan whose only reading of a hazard is a stroke width is a plan the
    # table beside it has to be consulted to understand.
    def reading
      parts = [ region ? "#{name}: #{dimensions}; enclosing bounds #{box}" : "#{name}: #{box}" ]
      parts << "dangerous" if dangerous?
      parts << "hazardous" if hazardous?
      parts << "nobody has walked in" if stub?
      parts.join(" - ")
    end
  end

  # WHERE THE GAP IN A SHARED WALL IS DRAWN. A segment, in pixels, plus the two
  # rooms it joins -- see `#doorway_between` and the header's rejected
  # alternative for why the arithmetic is in this file.
  Doorway = Data.define(:x1, :y1, :x2, :y2, :reading)

  # A STAIR, WHICH IS AN EDGE AND NOT A SHAPE. The captain's third ruling of
  # 2026-09-06: each floor is its own plane and a stair is a
  # `LocationConnection` with `travel_method: "taking stairs"`. So it is drawn
  # as a mark inside the room it leaves from, on the storey it leaves from, and
  # it appears once on each of the two storeys it joins.
  Stair = Data.define(:x, :y, :up, :reading)

  # ONE PLANE OF A PLACE THAT HAS AN INSIDE. `z` is a storey index and not a
  # height -- 2.5D, so there is nothing vertical to draw.
  #
  # `frontages` is a town's (`Town`), and none for anything else.
  Storey = Data.define(:z, :rooms, :doorways, :stairs, :frontages, :strips, :plots, :markers) do
    def initialize(z:, rooms:, doorways:, stairs:, frontages: [], strips: [], plots: [], markers: []) = super
  end

  # A THING OR A PERSON STANDING IN A ROOM, drawn as the floor it takes up at
  # its spot (the engine's `footprint.rs`: a person one pace by one, a thing
  # what its world file set or the kits table gives its piece), with its name.
  # Only what has a spot is drawn, and only from the layer this map is about:
  # one game's own copies when there is a playthrough, the world's own rows
  # when there is not; never the protagonist, who is the "you are here" mark,
  # and never this game's dead. In pixels in the plane's drawing.
  Marker = Data.define(:location_id, :name, :kind, :x, :y, :width, :height, :paces) do
    def person? = kind == :person
    def label = name.to_s.split(/\s+/).first(2).join(" ")
    def label_x = x + (width / 2.0)
    def label_y = y + (height / 2.0)
    def reading = "#{name}: #{person? ? "a person" : "a thing"}, #{paces.first} by #{paces.last} paces"
  end

  # A STRIP OF A PLANNED TOWN'S PLAN (`TownStrip`): the street, square or yard
  # as the plan drew it, whose stretches are the rooms drawn inside it. In
  # pixels in the plane's drawing.
  StripMark = Data.define(:position, :kind, :x, :y, :width, :height) do
    def reading = "strip #{position}, a #{kind}"
  end

  # A PLOT OF A PLANNED TOWN'S PLAN (`Plot`): the ground a building stands on,
  # its door cell, and the building's name, or its lot's kind before the town
  # is laid out. In pixels in the plane's drawing. A plotted building is
  # drawn here, where it stands, rather than as a frontage bar.
  PlotMark = Data.define(:position, :name, :kind, :side, :x, :y, :width, :height, :door_x, :door_y) do
    def label = name || kind || "a lot"
    def reading = "#{label} stands on plot #{position}, #{side} of its street, its door at the marked cell"
  end

  # A BUILDING FRONTING A TOWN'S STREET, drawn as a bar on the side of the
  # street the street's writer was told it fronts (`Town.frontage_side`, the
  # engine's `plan.rs`), with its name inside the street beside it. The
  # building has no box of its own -- the engine stands it on the street by a
  # doorway and nothing more -- so the bar is where it stands, not its size.
  # Several on one side are spread along it, in id order.
  #
  # `anchor` is where the label starts from, SVG's `text-anchor`.
  Frontage = Data.define(:name, :kind, :street, :side, :x1, :y1, :x2, :y2, :label_x, :label_y, :anchor) do
    def reading = "#{name}#{" (#{kind})" if kind.present?} fronts #{street} on the #{side} side"
  end

  # HOW LONG A FRONTAGE'S BAR IS, in paces; how far inside its own street it
  # is drawn, in pixels, so two buildings fronting the two streets either side
  # of one wall stay two bars; and how far in from the street's edge its label
  # sits.
  FRONTAGE_PACES = 4
  FRONTAGE_BAR_INSET = 4
  FRONTAGE_INSET = 14

  # A PLACE WITH AN INSIDE, and its storeys, highest first -- which is the order
  # a building is read in and not the order the integers come in.
  #
  # `plan_width` and `plan_height` are the drawing's viewport: the parent's own
  # footprint where it has one, widened to hold any room that sticks out of it.
  # A room outside its parent's footprint is a fault `rake game:doctor` reports
  # (`location_with_a_box_and_no_parent` is its neighbour); this page draws it
  # rather than cropping it, because a fault nobody can see is the thing this
  # page exists to stop.
  Interior = Data.define(:place, :footprint, :origin_x, :origin_y, :plan_width, :plan_height, :storeys, :own_plane) do
    # The lab constructs the same value without a Location; its plans are
    # interiors, while an independent room explicitly opts into its own plane.
    def initialize(own_plane: false, **attributes) = super

    def name = place.name
    def footprint? = !footprint.nil?
    def own_plane? = own_plane
    def svg_width = plan_width * PACE + (2 * MARGIN)
    def svg_height = plan_height * PACE + (2 * MARGIN)

    # The label occupies exactly its room, including the SVG viewport's margin.
    # Percentages let HTML text wrap at a readable size while the SVG scales;
    # the room key remains available when the room is too small for any label.
    def label_bounds(room)
      { left: (room.label_x + MARGIN).fdiv(svg_width) * 100,
        top: (room.label_y + MARGIN).fdiv(svg_height) * 100,
        width: room.label_width.fdiv(svg_width) * 100,
        height: room.label_height.fdiv(svg_height) * 100 }
    end
  end

  # `playthrough` is optional: a story has a map whether or not anybody is
  # playing it, and without one there is nowhere the party is standing.
  def initialize(story, playthrough: nil)
    @story = story
    @playthrough = playthrough
  end

  attr_reader :story, :playthrough

  # WHERE THE PARTY IS STANDING, or NIL when nobody is playing this world. A
  # story has a map before anybody plays it, and a picture that claimed somebody
  # was standing in the opening room would be inventing a game.
  def standing = playthrough&.current_location

  # WHERE THE WALK STARTS, and so which place is column zero: the party's room,
  # or -- with no party -- the room a game would open in, which is where the
  # hops would be counted from the moment anybody pressed start.
  def root
    @root ||= standing || story.opening_location
  end

  def nodes = layout.fetch(:nodes)

  def node_for(location) = nodes_by_id[location&.id]

  # EVERY DOORWAY, ONCE. The table holds two rows per door (the ruling of
  # 2026-09-03) and this collapses them onto the unordered pair, keeping the
  # lower-numbered end's row as `out` so the same door reads the same way every
  # time it is drawn.
  def edges
    @edges ||= connections.group_by { |row| [ row.location_id, row.connected_location_id ].minmax }
                          .filter_map { |(low, high), rows| build_edge(low, high, rows) }
  end

  # THE PICTURE'S SIZE. Read straight into the `viewBox`, so the drawing scales
  # to whatever width the page gives it and never has a coordinate outside it.
  def width = layout.fetch(:width)
  def height = layout.fetch(:height)

  # --- what the counts under the picture say --------------------------------

  def frontier_edges = edges.select(&:frontier?)
  def stub_count = nodes.count(&:stub?)
  def realized_count = nodes.count(&:realized?)
  def unvisited_count = nodes.count(&:frontier?)
  def hazardous_edges = edges.select(&:hazardous?)
  def one_sided_edges = edges.select(&:one_sided?)

  # PLACES WITH NOTHING LEADING OUT OF THEM. The dead end, named as a number: a
  # place the player can be standing in with no exit is the fault this page was
  # asked for, and a place that contains rooms is not one -- nobody stands in a
  # container.
  def dead_ends
    nodes.reject { |node| node.rooms.positive? }
         .select { |node| edges.none? { |edge| edge.from == node || edge.to == node } }
  end

  # --- the insides ----------------------------------------------------------

  # EVERY PLACE THAT HAS AN INSIDE, in id order.
  #
  # THE QUESTION IS NOT `Location#interior?`, and that is worth saying because it
  # reads as though it should be: a PLACED ROOM carries an extent as well as a
  # position, so `#interior?` is true of every room in every building and asking
  # it here would draw a plan of each one. What earns a plan is HOLDING A ROOM
  # THAT HAS BEEN PLACED -- or, for a place whose inside is declared and still
  # empty, carrying an extent and no position, which is `Location::Box`'s
  # `:footprint` shape and is exactly the shape a room does not have.
  def interiors
    @interiors ||= locations.select { |place| plan_worthy?(place) }
                            .map { |place| build_interior(place) }
  end

  def plan_worthy?(place)
    children_of(place).any?(&:placed?) || Location::Box.shape(place) == :footprint
  end

  def interiors? = interiors.any?

  # ONLY PLANES WITH ROOMS. A footprint with no position or children belongs
  # in the unplaced list, not in a picture that implies somebody laid it out.
  # Independent rooms use the same value and partial as a building's inside;
  # their origin is local, never a position relative to another place.
  def measured_plans
    @measured_plans ||= (interiors.reject { |plan| plan.storeys.empty? } +
                        locations.select(&:own_plane?).reject { |room| node_for(room).floor_error }.map { |room| build_own_plane(room) })
                       .sort_by { |plan| plan.place.id }
  end

  # A PLANNED TOWN'S PLANE IS DRAWN AS A TOWN (`Story::Map::TownPlan`), and
  # every other measured plan as a building's floor plan. The two lists
  # partition `measured_plans`.
  def town_plans
    @town_plans ||= measured_plans.select { |plan| town_plane?(plan) }.map do |plan|
      Story::Map::TownPlan.new(plan, town: plan.place.town, ways_out: ways_out_of(plan),
                                     home_id: building_in(plan.place, story.opening_location)&.id,
                                     here_id: building_in(plan.place, standing)&.id)
    end
  end

  def floor_plans = measured_plans.reject { |plan| town_plane?(plan) }

  # A container may have measured rooms yet no position of its own (a house
  # in a town, for example). Listing it here admits that missing relationship
  # without throwing away the plan of its inside. Malformed/unreadable boxes
  # are not silently lost either: only a room actually drawn is excluded.
  def unplaced_nodes
    drawn = measured_plans.flat_map { |plan| plan.storeys.flat_map { |storey| storey.rooms.map { |room| room.node.location.id } } }
    nodes.reject { |node| drawn.include?(node.location.id) }
  end

  private

  def town_plane?(plan) = !plan.own_plane? && plan.place.is_a?(Location) && plan.place.town&.planned? || false

  # THE BUILDING OF THIS TOWN THAT `location` IS, OR IS INSIDE, or nil: the
  # child of the town a walk up its parents reaches. A street of the town is
  # a child too, and is not a building, so it answers nil.
  def building_in(place, location)
    seen = []
    while location && !seen.include?(location.id)
      seen << location.id
      return (location.placed? ? nil : location) if location.parent_location_id == place.id

      location = locations_by_id[location.parent_location_id]
    end
    nil
  end

  # EVERY STAIR OUT OF A TOWN'S PLANE: from a room of the town to a place that
  # is not a placed room of the same town, so it has no position on this
  # plane. Marked where it leaves, linked to the far place's own entry -- its
  # plan when it has one, or its line in the list of places with no position.
  def ways_out_of(plan)
    drawn = measured_plans.map { |other| other.place.id }
    plan.storeys.select { |storey| storey.z.zero? }.flat_map(&:rooms).flat_map do |room|
      stair_ends_from(room.node.location)
        .reject { |far| far.parent_location_id == plan.place.id && far.placed? }
        .map do |far|
          Story::Map::TownPlan::WayOut.new(x: room.plan_box.x + (room.plan_box.width / 2.0), y: room.plan_box.y + (room.plan_box.depth / 2.0),
                                           from: room.name, to: far.name,
                                           anchor: drawn.include?(far.id) ? "plan-#{far.id}" : "place-#{far.id}")
        end
    end
  end

  # Every place in the story, loaded once, in id order. Everything else on this
  # page is a walk over this array rather than a query, so the picture is one
  # round trip and a node's neighbours are the same objects as the nodes.
  def locations
    @locations ||= story.locations.order(:id).to_a
  end

  def locations_by_id = @locations_by_id ||= locations.index_by(&:id)

  def nodes_by_id = @nodes_by_id ||= nodes.index_by { |node| node.location.id }

  def children_of(place)
    @children ||= locations.group_by(&:parent_location_id)
    @children.fetch(place.id, [])
  end

  # Both rows of every door in this story, ordered so that grouping them is
  # stable.
  def connections
    @connections ||= LocationConnection.where(location_id: locations.map(&:id))
                                       .order(:location_id, :connected_location_id).to_a
  end

  # WHO THE RECORD SAYS IS STANDING IN EACH ROOM -- `characters.location_id`,
  # which is `Character.present_in`'s set counted in one query rather than one
  # per node. The PARTY is not in it and cannot be: the protagonist and any
  # companion are wherever the PLAYTHROUGH is, which is the "you are here" mark
  # instead.
  #
  # THIS GAME'S DEAD ARE NOT IN IT EITHER, for the reason `Playthrough#cast_in`
  # exists: a corpse keeps its `location_id`, so the world's answer is no longer
  # this game's, and a node reading "2 present" for a room this playthrough has
  # emptied would be the instrument lying beside an item count that IS this
  # game's. Both counts on a node read the same layer or neither can be trusted.
  def people_by_location
    @people_by_location ||= begin
      present = story.characters.where.not(location_id: nil)
      present = present.where.not(id: dead_character_ids) if dead_character_ids.any?
      present.group(:location_id).count
    end
  end

  # WHOM THIS GAME HAS KILLED, or nothing at all when nobody is playing. An
  # absent vitals row is a body at full health (`Playthrough::Vitals::Condition`),
  # so the dead are exactly the rows that have run out, read in one query.
  def dead_character_ids
    @dead_character_ids ||= playthrough ? playthrough.vitals.where(hp_current: ..0).pluck(:character_id) : []
  end

  # WHAT IS LYING ON EACH FLOOR, from whichever of the two item layers this map
  # is about: one game's own copies when there is a playthrough, the world's
  # templates when there is not (`Item`'s header for the split).
  def things_by_location
    @things_by_location ||= begin
      scope = playthrough ? Item.of_playthrough(playthrough) : Item.templates
      scope.where(location_id: locations.map(&:id)).where(character_id: nil).group(:location_id).count
    end
  end

  # --- the layout -----------------------------------------------------------

  # THE WHOLE PICTURE, COMPUTED ONCE. A breadth-first walk out from `here`, then
  # one from the lowest-numbered place in each piece of the graph that walk did
  # not reach, each piece laid out in a band under the one before it.
  def layout
    @layout ||= begin
      placed = {}
      row_offset = 0

      walk_order.each do |start|
        next if placed.key?(start.id)

        hops = hops_from(start, placed)
        by_column = hops.group_by { |_id, column| column }
                        .transform_values { |pairs| pairs.map(&:first) }

        by_column.each do |column, ids|
          ids.each_with_index { |id, index| placed[id] = [ column, row_offset + index ] }
        end

        row_offset += by_column.values.map(&:size).max.to_i + 1
      end

      build_layout(placed)
    end
  end

  # THE ORDER PIECES OF THE GRAPH ARE WALKED IN: where the party is standing
  # first, then everywhere else in id order. Deterministic, which is the whole
  # point -- see the header.
  def walk_order
    ([ root ] + locations).compact.uniq
  end

  # HOW MANY HOPS EACH PLACE IN THIS PIECE OF THE GRAPH IS FROM ITS ROOT, in
  # discovery order -- so a place is laid out beside the place that leads to it
  # rather than beside whatever happens to share its id range. Neighbours are
  # queued in id order at every step, which is what makes the walk repeatable.
  def hops_from(root, already_placed)
    seen = { root.id => 0 }
    queue = [ root.id ]

    until queue.empty?
      id = queue.shift
      neighbours_of(id).each do |neighbour|
        next if seen.key?(neighbour) || already_placed.key?(neighbour)

        seen[neighbour] = seen[id] + 1
        queue << neighbour
      end
    end

    seen
  end

  # BOTH ENDS OF EVERY ROW THAT TOUCHES THIS PLACE, in id order. Undirected on
  # purpose: a door is two rows and the picture draws one line, so the walk must
  # cross a door the table only half recorded.
  def neighbours_of(id) = adjacency.fetch(id, [])

  def adjacency
    @adjacency ||= connections.each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |row, index|
      index[row.location_id] << row.connected_location_id
      index[row.connected_location_id] << row.location_id
    end.transform_values { |ids| ids.uniq.sort }
  end

  def build_layout(placed)
    columns = placed.values.map(&:first).max.to_i
    rows = placed.values.map(&:last).max.to_i

    nodes = locations.filter_map do |location|
      column, row = placed[location.id]
      next if column.nil?

      build_node(location, column, row)
    end

    {
      nodes: nodes,
      width: (2 * MARGIN) + (columns * COLUMN_STEP) + NODE_WIDTH,
      height: (2 * MARGIN) + (rows * ROW_STEP) + NODE_HEIGHT
    }
  end

  def build_node(location, column, row)
    Node.new(
      location: location,
      column: column,
      row: row,
      cx: MARGIN + (column * COLUMN_STEP) + (NODE_WIDTH / 2.0),
      cy: MARGIN + (row * ROW_STEP) + (NODE_HEIGHT / 2.0),
      people: people_by_location.fetch(location.id, 0),
      things: things_by_location.fetch(location.id, 0),
      rooms: children_of(location).count,
      here: !standing.nil? && location == standing,
      visited: !location.last_protagonist_visit.nil?
    )
  end

  def build_edge(low, high, rows)
    from = nodes_by_id[low]
    to = nodes_by_id[high]
    return nil if from.nil? || to.nil?

    out = rows.find { |row| row.location_id == low } || rows.first
    back = rows.find { |row| row.location_id == high && row != out }

    Edge.new(from: from, to: to, out: out, back: back,
             frontier: from.frontier? || to.frontier?)
  end

  # --- the floor plans ------------------------------------------------------

  def build_own_plane(room)
    Interior.new(place: room, footprint: [ room.width, room.depth ],
                 origin_x: 0, origin_y: 0, plan_width: room.width, plan_height: room.depth,
                 storeys: [ build_storey(room.z, [ room ], 0, 0) ], own_plane: true)
  end

  def build_interior(place)
    rooms = children_of(place).select(&:placed?).reject { |room| node_for(room).floor_error }
    footprint = place.interior? ? [ place.width, place.depth ] : nil
    origin_x, origin_y, plan_width, plan_height = self.class.plan_bounds(footprint, rooms)

    storeys = rooms.group_by { |room| room.box.z }.sort_by { |z, _| -z }.map do |z, on_this_storey|
      build_storey(z, on_this_storey, origin_x, origin_y)
    end
    storeys = with_the_plan(place.town, storeys, origin_x, origin_y) if place.town&.planned?

    Interior.new(place: place, footprint: footprint,
                 origin_x: origin_x, origin_y: origin_y,
                 plan_width: plan_width, plan_height: plan_height,
                 storeys: storeys)
  end

  # THE VIEWPORT ONE PLANE IS DRAWN IN, in paces: the parent's footprint at its
  # own origin, widened to hold any room outside it. Every storey of one place
  # gets the SAME viewport, which is ruling 3 as a drawing rule -- floors are
  # kept aligned, so a stairwell at (x, y) on one storey is at (x, y) on the
  # next, and two plans of one building must be readable one against the other.
  # A CLASS METHOD, so a caller drawing a plan off something other than this
  # story's rows gets the same viewport rule rather than a second one.
  def self.plan_bounds(footprint, rooms)
    boxes = rooms.map(&:box)
    min_x = ([ 0 ] + boxes.map(&:x)).min
    min_y = ([ 0 ] + boxes.map(&:y)).min
    max_x = ([ footprint&.first.to_i ] + boxes.map { |box| box.x + box.width }).max
    max_y = ([ footprint&.last.to_i ] + boxes.map { |box| box.y + box.depth }).max

    [ min_x, min_y, [ max_x - min_x, 1 ].max, [ max_y - min_y, 1 ].max ]
  end

  def build_storey(z, rooms, origin_x, origin_y)
    drawn = rooms.map { |room| build_room(room, origin_x, origin_y) }

    Storey.new(z: z, rooms: drawn,
               doorways: doorways_among(drawn),
               stairs: stairs_from(drawn),
               frontages: frontages_on(drawn),
               markers: markers_in(rooms, origin_x, origin_y))
  end

  # --- what stands in the rooms -----------------------------------------------

  # EVERY THING AND PERSON WITH A SPOT IN THESE ROOMS, as `Marker`s: things
  # first, then people, each in id order, so a person is drawn over the floor
  # a thing takes up rather than under it.
  def markers_in(rooms, origin_x, origin_y)
    ids = rooms.map(&:id)
    placed = ->(scope) { scope.where(location_id: ids).where.not(x: nil).where.not(y: nil).order(:id) }
    layer = playthrough ? Item.of_playthrough(playthrough) : Item.templates
    things = placed.call(layer.where(character_id: nil, within_id: nil))
    people = placed.call(story.characters.where(is_protagonist: false))
    people = people.where.not(id: dead_character_ids) if dead_character_ids.any?
    (things.to_a + people.to_a).map do |record|
      width, depth = footprint_of(record)
      Marker.new(location_id: record.location_id,
                 name: record.is_a?(Character) ? record.fullname : record.name,
                 kind: record.is_a?(Character) ? :person : :thing,
                 x: (record.x - origin_x) * PACE, y: (record.y - origin_y) * PACE,
                 width: width * PACE, height: depth * PACE, paces: [ width, depth ])
    end
  end

  # The engine's footprint for a row; one pace by one where no engine is built,
  # which is what every person and most things are.
  def footprint_of(record)
    Playthrough::RustEngine.footprint(record)
  rescue Playthrough::RustEngine::EngineError
    [ 1, 1 ]
  end

  # --- a planned town's plan ---------------------------------------------------

  # A PLANNED TOWN'S GROUND STOREY WITH ITS PLAN ON IT: every strip and every
  # plot, from the rows and nothing else, whether or not the town is laid
  # out yet -- before it is, the plan is the whole drawing.
  def with_the_plan(town, storeys, origin_x, origin_y)
    ground = storeys.find { |storey| storey.z.zero? } || Storey.new(z: 0, rooms: [], doorways: [], stairs: [])
    to_x = ->(paces) { (paces - origin_x) * PACE }
    to_y = ->(paces) { (paces - origin_y) * PACE }
    strips = town.strips.map do |strip|
      StripMark.new(position: strip.position, kind: strip.kind, x: to_x.call(strip.x), y: to_y.call(strip.y),
                    width: strip.width * PACE, height: strip.depth * PACE)
    end
    plots = town.plots.includes(:building).map do |plot|
      PlotMark.new(position: plot.position, name: plot.building&.name, kind: plot.kind || plot.building&.kind,
                   side: plot.side, x: to_x.call(plot.x), y: to_y.call(plot.y),
                   width: plot.width * PACE, height: plot.depth * PACE,
                   door_x: to_x.call(plot.door_x), door_y: to_y.call(plot.door_y))
    end
    planned = ground.with(strips: strips, plots: plots)
    (storeys - [ ground ] + [ planned ]).sort_by { |storey| -storey.z }
  end

  # --- a town's frontages -----------------------------------------------------

  # EVERY BUILDING FRONTING A STREET OF A TOWN ON THIS STOREY, each on the side
  # its street's writer is told it stands on. A street of a town is a placed
  # room whose parent has a `Town`; anything else fronts nothing.
  #
  # A BUILDING ON A PLOT is drawn on its plot instead (`#with_the_plan`).
  def frontages_on(rooms)
    rooms.flat_map do |room|
      street = room.node.location
      town = street.parent_location_id && locations_by_id[street.parent_location_id]&.town
      next [] unless town

      plotted = town.plots.filter_map(&:building_id)
      fronted_from(street).reject { |building, _| plotted.include?(building.id) }.group_by(&:last).flat_map do |side, pairs|
        pairs.each_with_index.map { |(building, _), index| build_frontage(room, building, side, index, pairs.size) }
      end
    end
  end

  # `[[building, side], ...]` for every building a doorway from `street` leads
  # into, in id order. The open sides are the street's walls no way out
  # crosses into another street of the town, as the engine's `plan.rs`
  # (`front`) reads them, so the side is the one its writer is told.
  def fronted_from(street)
    far = neighbours_of(street.id).filter_map { |id| locations_by_id[id] }
    wall = ->(other) { other.placed? && other.parent_location_id == street.parent_location_id && street.box.wall_towards(other.box) }
    open = Location::Box::WALLS - far.filter_map(&wall)

    far.reject(&wall).filter_map { |other| Town.building_of(other) }.uniq.sort_by(&:id)
       .map { |building| [ building, Town.frontage_side(story.id, building.id, open) ] }
  end

  # The bar `index` of `count` along `side` of `room`, just inside it, and its
  # label: inside the street beside a north or south bar, and over the end of
  # a west or east one, clear of the street's own name at its middle.
  def build_frontage(room, building, side, index, count)
    along = (index + 1).fdiv(count + 1)
    half = (FRONTAGE_PACES * PACE) / 2.0
    case side
    when Location::Box::NORTH, Location::Box::SOUTH
      north = side == Location::Box::NORTH
      x = room.x + (room.width * along)
      y = north ? room.y + FRONTAGE_BAR_INSET : room.y + room.height - FRONTAGE_BAR_INSET
      bar = [ x - half, y, x + half, y, x, north ? y + FRONTAGE_INSET : y - (FRONTAGE_INSET / 2.0), "middle" ]
    else
      west = side == Location::Box::WEST
      x = west ? room.x + FRONTAGE_BAR_INSET : room.x + room.width - FRONTAGE_BAR_INSET
      y = room.y + (room.height * along)
      bar = [ x, y - half, x, y + half, west ? x + FRONTAGE_BAR_INSET : x - FRONTAGE_BAR_INSET, y - half - FRONTAGE_BAR_INSET,
              west ? "start" : "end" ]
    end
    x1, y1, x2, y2, label_x, label_y, anchor = bar

    Frontage.new(name: building.name, kind: building.kind, street: room.name, side: side,
                 x1: x1, y1: y1, x2: x2, y2: y2, label_x: label_x, label_y: label_y, anchor: anchor)
  end

  def build_room(room, origin_x, origin_y)
    box = room.box
    plan_box = box.with(x: box.x - origin_x, y: box.y - origin_y)

    Room.new(node: node_for(room), box: box, plan_box: plan_box,
             x: plan_box.x * PACE, y: plan_box.y * PACE,
             width: plan_box.width * PACE, height: plan_box.depth * PACE,
             region: room.floor_shape_payload.nil? ? nil : room.floor_region.with(x: plan_box.x, y: plan_box.y))
  end

  # EVERY DOOR ON THIS STOREY: a pair of rooms the table says are walkable, whose
  # boxes touch. Two rooms connected but NOT touching get no door drawn and are
  # a fault worth seeing -- the edge is still on the graph above, which is where
  # it shows up.
  def doorways_among(rooms)
    rooms.combination(2).filter_map do |a, b|
      next unless connected?(a.node.location, b.node.location)

      if playthrough&.perception_profile == "walls_v1"
        perception_doorway(a, b)
      else
        self.class.doorway_between(a, b)
      end
    end
  end

  # Only pixels are Ruby's: the engine returns exact doubled local endpoints
  # for the very aperture used by sight and entry. Legacy maps keep their
  # historical two-pace symbol. No guessed doorway for unsupported geometry.
  def perception_doorway(a, b)
    @perception_rows ||= Playthrough::Requests.rows
    @perception_portals ||= {}
    portals = @perception_portals[a.node.location.id] ||= Playthrough::Requests.build(
      :perception_portals, rows: @perception_rows, location: a.node.location.id)
    portal = portals.find { |entry| entry.fetch("destination") == b.node.location.id }
    return if portal.nil?

    points = portal.fetch("opening_local_doubled").map do |x, y|
      [ a.x + x * PACE / 2.0, a.y + y * PACE / 2.0 ]
    end
    Doorway.new(x1: points[0][0], y1: points[0][1], x2: points[1][0], y2: points[1][1],
                reading: "#{a.name} <-> #{b.name}")
  end

  def connected?(a, b) = neighbours_of(a.id).include?(b.id)

  # WHERE THE GAP IN A WALL TWO ROOMS SHARE IS DRAWN. The wall itself is
  # `Location::Box#shared_wall`'s -- it moved there when slice 3's
  # `Location::Plan` had to name the wall a door is in, which is what the class
  # header said would move it -- so what is left here is the pixels.
  #
  # The intervals are half-open (`Location::Box`), so two rooms that share a wall
  # do not overlap: one's far edge is the other's near edge, exactly. The door is
  # `DOOR_PACES` wide at the middle of whatever length of wall they actually
  # share, and there is no door at all when they share a corner and nothing else.
  # A CLASS METHOD FOR `.plan_bounds`' REASON: it reads nothing but the two
  # rooms handed to it, and the lab's plan needs exactly this arithmetic.
  def self.doorway_between(a, b)
    wall = if a.region
      a.region.shared_wall(b.region || b.plan_box)
    elsif b.region
      b.region.shared_wall(a.plan_box)
    else
      a.plan_box.shared_wall(b.plan_box)
    end
    return nil if wall.nil?

    axis, at, from, to = wall
    middle = (from + to) / 2.0
    half = DOOR_PACES / 2.0
    near = [ middle - half, from ].max
    far = [ middle + half, to ].min
    reading = "#{a.name} <-> #{b.name}"

    if axis == :x
      Doorway.new(x1: at * PACE, y1: near * PACE, x2: at * PACE, y2: far * PACE, reading: reading)
    else
      Doorway.new(x1: near * PACE, y1: at * PACE, x2: far * PACE, y2: at * PACE, reading: reading)
    end
  end

  # A STAIR IS AN EDGE, so it is read off the connections and not off a shape:
  # every doorway out of a room on this storey whose `travel_method` is
  # "taking stairs" and whose far end stands on a different storey. Drawn in the
  # room it leaves from, so it appears once on each of the two plans it joins.
  #
  # ONLY BETWEEN SIBLINGS, and it is a rule about frames rather than about
  # stairs: a child's `z` is a storey of ITS OWN parent (`Location::Box`), so
  # comparing it with the `z` of a room in another building answers a question
  # nobody asked. A stair out of this building is still on the graph above,
  # marked on the edge, which is the plane it can honestly be drawn in.
  def stairs_from(rooms)
    rooms.flat_map do |room|
      parent_id = room.node.location.parent_location_id
      next [] if parent_id.nil?

      stair_ends_from(room.node.location).flat_map do |far|
        next [] if far.parent_location_id != parent_id
        next [] if far.box.nil? || far.box.z == room.box.z || node_for(far).floor_error

        other = build_room(far, room.box.x - room.plan_box.x, room.box.y - room.plan_box.y)
        self.class.stairs_between(room, other)
      end
    end
  end

  # Shared with the stored lab renderer. A shaped stair mark is an interior
  # anchor of each actual overlap region, not a claim of a recorded landing.
  def self.stairs_between(room, other)
    reading = "stairs to #{other.name}, storey #{other.box.z}"
    up = other.box.z > room.box.z
    unless room.region || other.region
      return [ Stair.new(x: room.centre_x, y: room.stair_y, up: up, reading: reading) ]
    end
    return [] unless (other.box.z - room.box.z).abs == 1

    anchors = if room.region
      room.region.overlap_anchors(other.region || other.plan_box)
    else
      other.region.overlap_anchors(room.plan_box)
    end
    anchors.map do |point|
      Stair.new(x: (point.x + 0.5) * PACE, y: (point.y + 0.5) * PACE, up: up,
                reading: "#{reading}; occupied overlap, exact landing not recorded")
    end
  end

  # WHERE THE STAIRS OUT OF THIS ROOM GO, once each. A door is two rows and both
  # of them name this room, so the far ends are collapsed before they are drawn
  # -- otherwise one stairwell would be marked twice on the same plan.
  def stair_ends_from(location)
    connections.filter_map { |row| far_end(row, location.id) if stair_from?(row, location) }
               .uniq.filter_map { |id| locations_by_id[id] }
  end

  def stair_from?(row, location)
    row.travel_method == "taking stairs" &&
      (row.location_id == location.id || row.connected_location_id == location.id)
  end

  def far_end(row, id)
    row.location_id == id ? row.connected_location_id : row.location_id
  end
end
