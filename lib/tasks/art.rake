# PICTURES FOR THE REN'PY EXPORT (app/models/artwork.rb), from fal's image
# models through `FalImageAgent`. Rake tasks because building is the rake
# tasks' job and never a front end's.
#
#   bin/rails 'art:prompts[The Lunar Cartographer]'
#       every picture the opening shows, its prompt in full, and the bill. Free:
#       no key is read and nothing is sent.
#
#   CAP=0.06 ONLY=c2 bin/rails 'art:generate[The Lunar Cartographer]'
#       makes the pictures named (all not yet kept, without ONLY), and refuses
#       to start if their bill is over CAP. AGAIN=1 makes a new take of a
#       picture already kept. This is the one command that spends.
#
# PLAYTHROUGH=<id or token> does what it does for `renpy:build`: one game's
# turns instead of the opening. Then `renpy:build` again shows the pictures.
namespace :art do
  desc "Print every prompt a story's opening (or PLAYTHROUGH=) would send to fal, and the bill. Free. Usage: rake 'art:prompts[<story id or title>]'"
  task :prompts, [ :story ] => :environment do |_task, args|
    plan = Artwork::Plan.new(RenpyTasks.export!(args[:story]))

    plan.pictures.each { |picture| ArtTasks.describe(picture) }
    plan.unpaintable.each { |location| puts "Not painted: l#{location.id} #{location.name} has no description." }

    pending = plan.select
    puts "The bill: #{ArtTasks.usd(Artwork::Plan.bill(plan.pictures))} for all #{plan.pictures.size} pictures; " \
         "#{ArtTasks.usd(Artwork::Plan.bill(pending))} for the #{pending.size} not kept yet."
  rescue Artwork::Plan::Refused => e
    abort e.message
  end

  desc "Make a story's pictures through fal, refusing a bill over CAP. Usage: CAP=<usd> [ONLY=c2,l1] [AGAIN=1] rake 'art:generate[<story id or title>]'"
  task :generate, [ :story ] => :environment do |_task, args|
    cap = ArtTasks.cap!
    plan = Artwork::Plan.new(RenpyTasks.export!(args[:story]))
    pictures = plan.select(only: ENV["ONLY"]&.split(","), again: ENV["AGAIN"].present?)
    abort "Nothing to make: every picture asked for is kept already (AGAIN=1 makes a new take)." if pictures.empty?

    bill = Artwork::Plan.bill(pictures)
    Artwork::Painter.within_cap!(bill, cap)
    puts "Making #{pictures.map(&:key).join(", ")}: #{ArtTasks.usd(bill)} at list price, under a cap of #{ArtTasks.usd(cap)}."

    painter = Artwork::Painter.new(agent: FalImageAgent.new(key: FalImageAgent.key_from_1password), cap: cap)
    painter.paint!(pictures)
    puts "Booked #{ArtTasks.usd(painter.spent)} at list price. `bin/rails renpy:build` shows them."
  rescue Artwork::Plan::Refused, Artwork::Painter::OverCap, FalImageAgent::Error => e
    warn "Booked #{ArtTasks.usd(painter.spent)} at list price before stopping." if painter&.spent&.positive?
    abort e.message
  end
end

module ArtTasks
  def self.usd(amount) = Artwork::Painter.usd(amount)

  # CAP is required: a run with no ceiling is not one this task starts.
  def self.cap!
    named = ENV["CAP"].to_s.strip
    abort "Set CAP=<USD>, the most this run may spend; `rake art:prompts` prints the bill." if named.empty?

    cap = BigDecimal(named, exception: false)
    abort "CAP=#{named.inspect} is not an amount in USD." if cap.nil? || cap.negative?

    cap
  end

  def self.describe(picture)
    stored = picture.stored
    puts "== #{picture.key}  #{picture.label} -- #{picture.kind}" \
         "#{" (#{picture.expression})" unless picture.expression == Artwork::NEUTRAL}, #{picture.width}x#{picture.height}"
    puts "   #{picture.endpoint}  #{usd(FalImageAgent::PRICES.fetch(picture.endpoint))}"
    puts "   #{FalImageAgent::REMOVE_BACKGROUND}  #{usd(FalImageAgent::PRICES.fetch(FalImageAgent::REMOVE_BACKGROUND))}  (cut-out)" if picture.cutout
    puts "   reference image: #{picture.source_key}'s kept portrait" if picture.source_key
    puts "   kept: artwork #{stored.id}, #{stored.shown_path}" if stored
    puts
    puts picture.prompt
    puts
  end
end
