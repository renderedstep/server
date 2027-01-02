# THE CELLS A REALIZED ROOM HELD, READ BACK FROM THE STORED ROW, AND THE
# GEOMETRY A PLACING PHRASE IS JUDGED WITH.
#
# `Eval::Realization::Stage::Standing#layout` writes the hash this wraps; this
# class only reads it, so a set can be scored again offline. It owns the four
# questions a phrase asks of a floor -- is this cell on a wall, in a corner, how
# far from a door, how far from another thing -- and nothing about prose
# (`Story::Audit::Placing`) or about which flag to raise
# (`Eval::Realization::Scorer#judge_placed_off_its_words`).
#
# A WALL IS A CELL WITH NO FLOOR BESIDE IT, not a row of a bounding box, so a
# room whose floor is an L (`Location::FloorShape`) has walls where the recess
# is. That is why a shaped room stores its cells and a rectangle does not.
#
# EVERY PHRASE IS JUDGED AGAINST THE CELLS THE THING OCCUPIES, not against its
# corner cell: a two-by-one bench that touches the east wall is against it.
class Eval::Realization::Layout
  STEP = { "north" => [ 0, -1 ], "south" => [ 0, 1 ], "west" => [ -1, 0 ], "east" => [ 1, 0 ] }.freeze
  COMPASS = STEP.keys.freeze
  OPPOSITE = { "north" => "south", "south" => "north", "east" => "west", "west" => "east" }.freeze

  attr_reader :doors

  def initialize(hash)
    @hash = hash.is_a?(Hash) ? hash : {}
    @cells = floor_cells
    @doors = @hash["doors"]&.map { |cell| cell.map(&:to_i) }
  end

  def laid_out? = @cells.any?
  def cells = @cells.to_a
  def fixtures = Array(@hash["fixtures"])
  def people = Array(@hash["people"])
  # Ways out walked through that the engine gave no door cell to: a "by the
  # door" in a room with one of these cannot be called wrong.
  def ways_unplaced = @hash["ways_unplaced"].to_i
  def climbs = @hash["climbs"].to_i

  def edge?(cell, side)
    dx, dy = STEP.fetch(side)
    @cells.include?(cell) && !@cells.include?([ cell[0] + dx, cell[1] + dy ])
  end

  def on_wall?(cell) = COMPASS.any? { |side| edge?(cell, side) }

  def corner?(cell)
    (edge?(cell, "north") || edge?(cell, "south")) && (edge?(cell, "east") || edge?(cell, "west"))
  end

  def named_corner?(cell, north_south, east_west) = edge?(cell, north_south) && edge?(cell, east_west)
  def walls_of(cell) = COMPASS.select { |side| edge?(cell, side) }

  # The cells a record covers: its spot and its footprint, or nil when unplaced.
  def cover(record)
    return nil if record["x"].nil? || record["y"].nil?

    width = record["width"] || 1
    depth = record["depth"] || 1
    (0...width).flat_map { |i| (0...depth).map { |j| [ record["x"] + i, record["y"] + j ] } }
  end

  # Whole paces between the two nearest cells, diagonals counting as one.
  def gap(left, right)
    left.product(right).map { |p, q| [ (p[0] - q[0]).abs, (q[1] - p[1]).abs ].max }.min
  end

  private

  def floor_cells
    return @hash["cells"].map { |cell| cell.map(&:to_i) }.to_set if @hash["cells"].is_a?(Array)

    box = @hash["box"]
    return Set.new if box.nil?

    (box["x"]...(box["x"] + box["width"])).flat_map { |x| (box["y"]...(box["y"] + box["depth"])).map { |y| [ x, y ] } }.to_set
  end
end
