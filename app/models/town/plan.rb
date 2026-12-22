# THE CHECKS THAT GUARD A TOWN'S DESIGNED PLAN, each the reader's own rule
# said back (the engine's `town::lay_out_plan`, `town::designed_plan`), so a
# plan the engine would lay out wrongly or not at all is named before it is
# laid out rather than found afterwards in a street nobody can reach.
#
# ONE STATEMENT, TWO READERS. `WorldSeed::Loader#validate_towns!` asks it of
# a file's plan block, built as unsaved rows, and refuses the file on the
# first problem; `Story::Doctor#towns` asks it of the stored rows and reports
# every one. Neither restates a rule, so the file and the database cannot
# disagree about what a sound plan is.
#
# WHAT IS NOT HERE needs the rest of the world: a building's footprint against
# its plot, a building of a planned town with no plot, and a stretch past the
# designed doorway cap are the doctor's alone (`Story::Doctor#planned_town`),
# since a file's buildings are not rows until it loads.
class Town::Plan
  # One problem: a stable code for the doctor's finding and a sentence.
  Problem = Data.define(:code, :message)

  attr_reader :name, :strips, :plots, :footprint

  # `strips` and `plots` in position order; `footprint` the town's
  # `[width, depth]`, or nil when it has none (the engine then sizes it to
  # what the plan reaches).
  def initialize(name:, strips:, plots:, footprint:)
    @name = name
    @strips = strips
    @plots = plots
    @footprint = footprint
  end

  # The plan of a stored town.
  def self.of(town)
    place = town.location
    footprint = [ place.width, place.depth ] if place.width && place.depth
    new(name: place.name, strips: town.strips.to_a, plots: town.plots.to_a, footprint: footprint)
  end

  # THE STREET COUNT A PLAN STANDS FOR: its strips that are not a square,
  # and whether its first strip is one -- what `Town#streets` and
  # `Town#square` say of a planned town.
  def streets = strips.count { |strip| strip.kind != Town::SQUARE }
  def square? = strips.first&.kind == Town::SQUARE

  # Every problem, in a fixed order: strips, then each plot, then pairs.
  def problems
    strip_problems + names_twice + plots.flat_map { |plot| plot_problems(plot) } + overlaps
  end

  # The problems of the row against the plan it carries.
  def count_problems(town)
    return [] if town.streets == streets && town.square == square?

    [ Problem.new(:town_count_off_its_plan,
                  "#{name}'s plan has #{streets} street(s)#{" and a square" if square?}, and its town row says " \
                  "#{town.streets}#{" and a square" if town.square}; a planned town's count is its plan's") ]
  end

  private

  def strip_problems
    return [] if footprint.nil?

    strips.reject { |strip| strip.box.inside_footprint?(*footprint) }.map do |strip|
      Problem.new(:strip_outside_the_town,
                  "#{name}'s strip #{strip.position} (#{strip.box}) is outside its footprint of #{footprint.join("x")}")
    end
  end

  # A name is one room (`TownStrip`), so two strips of one plan named alike
  # would be two rooms the player cannot tell apart.
  def names_twice
    named = strips.select { |strip| strip.name.present? }
    named.group_by { |strip| WorldSeed.natural_key(strip.name) }.values.select(&:many?).map do |alike|
      Problem.new(:strip_named_twice,
                  "#{name}'s strips #{alike.map(&:position).join(" and ")} are both named #{alike.first.name.inspect}; " \
                  "a name is one room")
    end
  end

  def plot_problems(plot)
    label = "#{name}'s plot #{plot.position}#{" (#{plot.building.name})" if plot.building}"
    if plot.strip_row.nil?
      return [ Problem.new(:plot_on_no_strip, "#{label} fronts strip #{plot.strip}, which the plan does not hold") ]
    end

    found = []
    if footprint && !plot.box.inside_footprint?(*footprint)
      found << Problem.new(:plot_outside_the_town,
                           "#{label} (#{plot.box}) is outside the town's footprint of #{footprint.join("x")}")
    end
    if !plot.touches_its_strip?
      found << Problem.new(:plot_off_its_street,
                           "#{label} stands #{plot.side} of strip #{plot.strip} and does not share its " \
                           "#{plot.frontage_wall} wall with it, so no door could open onto the street")
    elsif !plot.door_on_the_shared_edge?
      found << Problem.new(:door_off_the_shared_edge,
                           "#{label}'s door cell #{plot.door} is not on the edge it shares with strip #{plot.strip}")
    end
    found
  end

  def overlaps
    plots.combination(2).filter_map do |one, other|
      next unless one.box.overlaps?(other.box)

      Problem.new(:plots_overlap, "#{name}'s plots #{one.position} and #{other.position} overlap")
    end
  end
end
