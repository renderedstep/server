# Nullable columns are migrated by bin/update. This rollout only diagnoses:
# no profile enablement, invented stance, description rewrite or model call.
class Update::Steps::RoomPerception < Update::Step
  def self.key = :room_perception
  def self.reason = "check recorded room viewpoints without enabling or backfilling games"
  def self.reports_only? = true

  def call
    games = Playthrough.where.not(perception_profile: nil)
    lines = Story.where(id: games.select(:story_id)).order(:id).flat_map do |story|
      Playthrough::Requests.build(:perception_findings, story: story.id).fetch("findings").map do |found|
        "[by hand] #{story.title}: #{found.fetch('code')}: #{found.fetch('message')}"
      end
    end
    lines << "#{games.count} opted-in game(s) checked; no profiles, stances or saved descriptions changed."
    report(changed: false, lines: lines)
  end
end
