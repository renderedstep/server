# EXACT OCCUPIED FLOOR, read by the same Rust geometry that plays the room.
# This immutable value is not a second polygon implementation: validation,
# scan bands, labels, shared walls and sampling all come from engine::region.
# Missing/null shapes keep Box's existing behavior. Bad shaped data raises;
# the doctor reads it separately, never silently substituting its rectangle.
class Location::FloorShape
  class Invalid < ArgumentError; end

  attr_reader :bounds, :shape, :geometry

  # ActiveRecord's JSON type reads invalid JSON bytes as nil. Preserve that
  # corruption for validation/doctor instead of mistaking it for a rectangle.
  def self.raw(record)
    value = record["floor_shape"]
    if value.nil? && record.respond_to?(:floor_shape_before_type_cast)
      bytes = record.floor_shape_before_type_cast
      return JSON.parse(bytes) if bytes.is_a?(String)
    end
    value
  rescue JSON::ParserError
    bytes
  end

  def self.of(record)
    return Location::Box.of(record) if raw(record).nil?

    new(record)
  end

  def self.overlap?(one, other)
    return false unless one && other
    return other.overlaps?(one) if other.is_a?(self)

    one.overlaps?(other)
  end

  def initialize(record)
    @shape = immutable(self.class.raw(record).deep_dup)
    @attributes = immutable(Location::Box::COLUMNS.index_with { |key| record[key] }.merge("floor_shape" => @shape))
    @geometry = immutable(query)
    @bounds = Location::Box.of(@attributes)
    freeze
  end

  def attributes = @attributes
  def area = geometry.fetch("area")
  def label = geometry["label"]
  def outline = geometry.fetch("outline")
  def anchor = Location::Spot.new(*geometry.fetch("anchor"))
  def bands = geometry.fetch("bands").map { |band| Location::Box.new(**band.symbolize_keys) }
  def label_box = bands.min_by { |band| [ -band.width * band.depth, band.y, band.x ] }
  def to_h = shape
  def to_s = "#{label || "rectangular"} floor, #{area} square paces (bounds #{bounds})"

  def contains?(spot)
    spot && query(point: spot.to_h).fetch("contains")
  end

  def overlaps?(other) = query(other: row_of(other)).fetch("overlaps")
  def shared_ground(other) = query(other: row_of(other)).fetch("shared_ground").map { |band| Location::Box.new(**band.symbolize_keys) }
  def shares_ground?(other) = shared_ground(other).any?
  def overlap_anchors(other) = query(other: row_of(other)).fetch("overlap_anchors").map { |point| Location::Spot.new(*point) }

  # The Box shared-wall contract, but selected from actual floor boundaries.
  # Endpoints are absolute in the parent's plane, symmetric in both directions.
  def shared_wall(other)
    door = query(other: row_of(other))["door"]
    return nil unless door

    (x1, y1), (x2, y2) = door.values_at("from", "to")
    x1 == x2 ? [ :x, x1, *[ y1, y2 ].minmax ] : [ :y, y1, *[ x1, x2 ].minmax ]
  end

  def shares_a_wall?(other) = !shared_wall(other).nil?
  def sample(seed:) = Location::Spot.new(*query(seed: seed.to_s).fetch("sample"))
  def clamp(spot) = Location::Spot.new(*query(point: spot.to_h).fetch("clamped"))
  def with(**changes) = self.class.new(attributes.merge(changes.stringify_keys))

  private

  def row_of(other)
    other.is_a?(self.class) ? other.attributes : other.to_h.stringify_keys
  end

  def query(**arguments)
    answer = Playthrough::Requests.build(:floor_geometry, rows: "{}", room: attributes, **arguments)
    raise Invalid, answer.fetch("invalid") if answer.key?("invalid")

    answer
  end

  def immutable(value)
    case value
    when Hash then value.each { |key, part| immutable(key); immutable(part) }
    when Array then value.each { |part| immutable(part) }
    end
    value.freeze
  end
end
