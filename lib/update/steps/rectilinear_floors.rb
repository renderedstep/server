# Rollout is a check, never a backfill. Migrate/build are bin/update's own
# stages; this step proves the new reader can read saved outlines and reports
# malformed ones for manual attention. It never enables a world's profile.
class Update::Steps::RectilinearFloors < Update::Step
  def self.key = :rectilinear_floors
  def self.reason = "check saved floor outlines without reshaping rooms or enabling generation"
  def self.reports_only? = true

  def call
    rooms = Location.where.not(floor_shape: nil).order(:id)
    lines = rooms.filter_map do |room|
      room.floor_region
      nil
    rescue Location::FloorShape::Invalid => e
      "[by hand] #{room.name} (#{room.id}): #{e.message}"
    end
    lines << "#{rooms.count} saved floor shape(s) checked; no rooms reshaped and no generation profiles enabled."
    report(changed: false, lines: lines)
  end
end
