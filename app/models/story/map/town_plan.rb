# A PLANNED TOWN'S PLANE, DRAWN AS A TOWN. The owner's hand drawing of
# Pitmouth is the look (paper, serif names, a scale bar in metres and paces);
# the records are the content. Everything this value holds comes off a row:
# the strips (`TownStrip`), the plots and their door cells (`Plot`), the
# rooms laid out on the strips, and the stairs out of them. The drawing's
# contours, trees, fields and spoil heaps are not records, so they are not
# here; ground outside the streets is drawn only once it is a room. A stair
# to a place with no position in this plane (the Pit-Head's stair to the
# First Floor) is a mark and a link to that place's own entry on the page,
# never an outline under the ground.
#
# IN PACES, NOT PIXELS. A town is hundreds of paces across and its labels
# have to be legible both on a phone and on a desk, so the viewBox is the
# town's own unit and the page scales it. `Story::Map::PACE` is the unit of
# the building plans and is not used here.
#
# TWO LABEL SETS, NOT ONE. A label sized for a desk is unreadable on a phone
# once the whole town is scaled to the screen, and one sized for a phone
# swamps the town on a desk. So the placement below runs twice, once per
# entry of `TYPE`, and the stylesheet shows the set for the width it is at.
# Placement is a function of the records and these constants alone -- no die,
# nothing stored -- for `Story::Map`'s reason.
#
# UPRIGHT AND ITALIC. A place's own name (a building on its plot, a named
# square or yard) is upright; a street's name is italic, because a street's
# name is the plan's -- it is the words the plan gives its strips and its
# lots end in (`TownStrip#street`). A lot's name is the plan's too, and is on
# its hover rather than on the paper, as the drawing left its cottages
# unlabelled.
class Story::Map::TownPlan
  # LABEL SIZES, in paces, for each of the two widths the page is read at.
  # `wide` is about 2 px a pace (a desk); `narrow` is about 0.7 (a phone).
  TYPE = {
    wide: { place: 7.0, street: 6.0, note: 5.0 },
    narrow: { place: 12.0, street: 10.0, note: 8.0 }
  }.freeze

  # THE TOWN `TYPE` IS SIZED FOR, in paces across: at 2 px a pace (a desk) or
  # 0.7 (a phone), a town this wide fills the page. The page scales a smaller
  # town up to fill the same width -- a town the engine draws is often under
  # a hundred paces -- so its labels are scaled down by the same share, and
  # on the screen they come out the size they would on a town this wide. A
  # town as wide or wider (Pitmouth) keeps `TYPE` as it is.
  TYPE_ACROSS = 500.0

  # HOW WIDE A CHARACTER IS, as a fraction of the size, for a serif face: an
  # estimate, which is all a server-side layout can have. Generous, so an
  # estimate that is short of the real width still clears its neighbour.
  GLYPH = 0.58
  LINE = 1.15

  # A NAME LONGER THAN THIS, in characters, is set on two lines.
  WRAP = { wide: 24, narrow: 16 }.freeze

  # THE GAP between a thing and its label, in paces at size 1; and how many
  # steps further out a label may be pushed, with a leader line, before it is
  # set where it first wanted to go whatever it overlaps.
  GAP = 0.25
  STEPS = 6

  # A YARD OR A SQUARE: ground a person stands in rather than walks along.
  OPEN_GROUND = %w[square courtyard].freeze

  Ground = Data.define(:kind, :x, :y, :width, :height, :name, :street) do
    def open? = OPEN_GROUND.include?(kind)
    def reading = [ name || "a #{kind}", ("on #{street}" if street && street != name), "a #{kind}, #{width} by #{height} paces" ].compact.join(", ")
  end

  # A ROOM OF THE TOWN ON THE PLAN: one stretch of a strip.
  Stretch = Data.define(:room) do
    def x = room.box.x
    def y = room.box.y
    def width = room.box.width
    def height = room.box.depth
    def here? = room.here?
    def reading = room.reading
  end

  # A PLOT, WITH WHAT STANDS ON IT. `named` is a building the world seeds
  # on this plot (the plan names it); a lot the engine dealt has a `kind`
  # and a name of the plan's making.
  Building = Data.define(:plot, :name, :named, :home, :here, :x, :y, :width, :height, :door_x, :door_y) do
    def label = name || plot.kind || "a lot"
    def laid_out? = !name.nil?
    def reading
      parts = [ label, "plot #{plot.position}, #{plot.side} of its street, #{width} by #{height} paces" ]
      parts << "where the game begins" if home
      parts << "you are here" if here
      parts << "not laid out yet" unless laid_out?
      parts.join(" - ")
    end
  end

  # A STAIR OUT OF THIS PLANE, from the room it is in to a place drawn
  # elsewhere on the page (or listed as having no position). `anchor` is that
  # entry's fragment.
  WayOut = Data.define(:x, :y, :from, :to, :anchor) do
    def reading = "stairs from #{from} to #{to}; #{to} has its own plan, not drawn under this one"
  end

  # ONE LABEL: its lines, its box (left, top, width, height, in paces), its
  # style, whether it is set along a vertical street, and the leader from it
  # to what it names when it has been pushed away. `href` links it.
  Label = Data.define(:lines, :left, :top, :width, :height, :size, :style, :vertical, :leader, :href, :note, :note_size) do
    def initialize(note: nil, note_size: nil, **attributes) = super
    def cx = left + (width / 2.0)
    def cy = top + (height / 2.0)
    # The baseline of line `index` of a horizontal label, and of its note.
    def baseline(index) = top + (size * (0.85 + (index * LINE)))
    def note_baseline = top + (lines.size * size * LINE) + (note_size * 0.85)
    def overlaps?(left2, top2, width2, height2)
      left < left2 + width2 && left2 < left + width && top < top2 + height2 && top2 < top + height
    end
  end

  Box = Data.define(:x, :y, :width, :height) do
    def cx = x + (width / 2.0)
    def cy = y + (height / 2.0)
    def right = x + width
    def bottom = y + height
  end

  attr_reader :interior, :town, :width, :height, :grounds, :stretches, :buildings, :ways_out, :frontages

  # `interior` is the town's `Story::Map::Interior`; `home` and `here` are the
  # ids of the buildings where the game begins and where the party stands.
  def initialize(interior, town:, ways_out:, home_id:, here_id:)
    @interior = interior
    @town = town
    @width = interior.plan_width
    @height = interior.plan_height
    ground = interior.storeys.find { |storey| storey.z.zero? }
    @frontages = ground&.frontages || []
    @stretches = (ground&.rooms || []).map { |room| Stretch.new(room: room) }
    @grounds = town.strips.map do |strip|
      Ground.new(kind: strip.kind, x: strip.x - interior.origin_x, y: strip.y - interior.origin_y,
                 width: strip.width, height: strip.depth, name: strip.name, street: strip.street)
    end
    @buildings = town.plots.includes(:building).map do |plot|
      Building.new(plot: plot, name: plot.building&.name, named: plot.kind.nil? && !plot.building_id.nil?,
                   home: !home_id.nil? && plot.building_id == home_id, here: !here_id.nil? && plot.building_id == here_id,
                   x: plot.x - interior.origin_x, y: plot.y - interior.origin_y, width: plot.width, height: plot.depth,
                   door_x: plot.door_x - interior.origin_x, door_y: plot.door_y - interior.origin_y)
    end
    @ways_out = ways_out
    @labels = {}
  end

  def name = interior.name

  # THE TOWN'S EDGE, if it records one: the place's own footprint.
  def footprint = interior.footprint

  # THE LABELS FOR ONE WIDTH, `:wide` or `:narrow`.
  def labels(width) = @labels[width] ||= place_labels(type(width), WRAP.fetch(width))

  # THE LABEL SIZES FOR ONE WIDTH, scaled to this town (`TYPE_ACROSS`).
  def type(width)
    share = [ self.width / TYPE_ACROSS, 1.0 ].min
    TYPE.fetch(width).transform_values { |size| size * share }
  end

  # --- the scale bar ------------------------------------------------------

  # A ROUND NUMBER OF METRES that is about a fifth of the town across, and the
  # same for paces, each as its share of the drawing's width -- the page sets
  # each bar as a percentage, so it scales with the drawing and its numbers
  # stay screen-sized.
  def metres_bar = scale_bar(Location::Box::METRES_PER_PACE)
  def paces_bar = scale_bar(1)

  private

  def scale_bar(unit_per_pace)
    target = width * unit_per_pace / 5.0
    step = [ 1, 2, 5 ].flat_map { |base| (0..4).map { |power| base * (10**power) } }.sort.select { |value| value <= target }.max || 1
    paces = step / unit_per_pace.to_f
    { value: step, percent: paces.fdiv(width) * 100 }
  end

  # --- where the names go ---------------------------------------------------

  def place_labels(type, wrap)
    placed = []
    taken = buildings.select(&:named).map { |building| box_of(building) } + ways_out.map { |way| Box.new(x: way.x - 2, y: way.y - 2, width: 4, height: 4) }

    street_labels(type).each { |label| placed << label }
    grounds.select(&:open?).select(&:name).each do |ground|
      placed << set(lines_for(ground.name, wrap), type[:place], "place", box_of(ground), placed, taken, inside: true)
    end
    ways_out.each do |way|
      placed << set([ "stairs to #{way.to}" ], type[:note], "way", Box.new(x: way.x - 1, y: way.y - 1, width: 2, height: 2), placed, taken,
                    href: "##{way.anchor}")
    end
    labelled = buildings.select { |building| building.named || building.home || building.here }
    labelled.sort_by { |building| [ building.home ? 0 : 1, -(building.width * building.height), building.plot.position ] }.each do |building|
      lines = lines_for(building.label, wrap)
      note = [ ("where the game begins" if building.home), ("you are here" if building.here) ].compact.join("; ")
      style = building.home || building.here ? "place home" : "place"
      label = set(lines, type[:place], style, box_of(building), placed, taken, note: note.presence && [ note, type[:note] ])
      placed << label
    end
    placed
  end

  # ONE NAME A STREET, set along the longest of its strips. A strip with no
  # street of its own is its own street; a yard or a square is a place.
  def street_labels(type)
    grounds.reject(&:open?).group_by { |ground| ground.street || ground.name || "#{ground.kind} #{ground.x},#{ground.y}" }
           .filter_map do |key, strips|
      next if strips.all? { |ground| ground.name.nil? && ground.street.nil? }

      strip = strips.max_by { |ground| [ [ ground.width, ground.height ].max, -ground.x, -ground.y ] }
      size = type[:street]
      length = key.length * size * GLYPH
      vertical = strip.height > strip.width
      box = box_of(strip)
      if vertical
        Label.new(lines: [ key ], left: box.cx - (size / 2.0), top: (box.cy - (length / 2.0)).clamp(0, [ height - length, 0 ].max), width: size, height: length,
                  size: size, style: "street", vertical: true, leader: nil, href: nil)
      else
        Label.new(lines: [ key ], left: box.cx - (length / 2.0), top: box.cy - (size / 2.0), width: length, height: size,
                  size: size, style: "street", vertical: false, leader: nil, href: nil)
      end
    end
  end

  def box_of(thing) = Box.new(x: thing.x, y: thing.y, width: thing.width, height: thing.height)

  def lines_for(name, wrap)
    return [ name ] if name.length <= wrap

    words = name.split
    cut = (1...words.size).min_by { |index| (words[0...index].join(" ").length - words[index..].join(" ").length).abs }
    cut ? [ words[0...cut].join(" "), words[cut..].join(" ") ] : [ name ]
  end

  # THE FIRST SPOT AROUND `box` THAT IS CLEAR of every label set so far and
  # every named building, inside the drawing: inside it if asked and it
  # fits, then above, below, right and left, then each of those a step further
  # out with a leader. If none is clear, the first spot, overlapping.
  def set(lines, size, style, box, placed, taken, inside: false, note: nil, href: nil)
    note_lines = note ? 1 : 0
    note_size = note&.last || 0
    width = [ lines.map { |line| line.length * size * GLYPH }.max, note ? note.first.length * note_size * GLYPH : 0 ].max
    height = (lines.size * size * LINE) + (note_lines * note_size * LINE)
    gap = size * GAP
    spots = []
    if inside && width <= box.width && height <= box.height
      [ 0.25, 0.5, 0.75 ].each { |at| spots << [ box.cx - (width / 2.0), (box.y + (box.height * at) - (height / 2.0)).clamp(box.y, box.bottom - height), 0 ] }
    end
    (0..STEPS).each do |step|
      out = gap + (step * size)
      spots << [ box.cx - (width / 2.0), box.y - out - height, step ]
      spots << [ box.cx - (width / 2.0), box.bottom + out, step ]
      spots << [ box.right + out, box.cy - (height / 2.0), step ]
      spots << [ box.x - out - width, box.cy - (height / 2.0), step ]
    end
    left, top, step = spots.find do |spot_left, spot_top, _|
      inside_drawing?(spot_left, spot_top, width, height) &&
        placed.none? { |other| other.overlaps?(spot_left, spot_top, width, height) } &&
        taken.none? { |other| other != box && intersects?(other, spot_left, spot_top, width, height) }
    end || spots.select { |spot_left, spot_top, _| inside_drawing?(spot_left, spot_top, width, height) }
                .min_by { |spot_left, spot_top, _| crowding(spot_left, spot_top, width, height, placed, taken, box) } || spots.first

    Label.new(lines: lines, note: note&.first, note_size: note&.last, left: left, top: top, width: width, height: height, size: size, style: style,
              vertical: false, leader: step.positive? ? leader(box, left, top, width, height) : nil, href: href)
  end

  # HOW MUCH OF A SPOT IS ALREADY COVERED, in square paces: the least-bad
  # place when no spot is clear. `min_by` keeps the earliest of a tie.
  def crowding(left, top, width, height, placed, taken, box)
    others = placed.map { |label| Box.new(x: label.left, y: label.top, width: label.width, height: label.height) } +
             taken.reject { |other| other == box }
    others.sum do |other|
      across = [ left + width, other.right ].min - [ left, other.x ].max
      down = [ top + height, other.bottom ].min - [ top, other.y ].max
      across.positive? && down.positive? ? across * down : 0
    end
  end

  def inside_drawing?(left, top, width, height)
    left >= 0 && top >= 0 && left + width <= self.width && top + height <= self.height
  end

  def intersects?(box, left, top, width, height)
    box.x < left + width && left < box.right && box.y < top + height && top < box.bottom
  end

  # FROM THE NEAREST EDGE OF THE LABEL TO THE NEAREST EDGE OF WHAT IT NAMES.
  def leader(box, left, top, width, height)
    label_x = box.cx.clamp(left, left + width)
    label_y = box.cy.clamp(top, top + height)
    [ label_x, label_y, label_x.clamp(box.x, box.right), label_y.clamp(box.y, box.bottom) ]
  end
end
