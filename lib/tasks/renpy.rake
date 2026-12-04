# A SCENE AS A REN'PY VISUAL NOVEL (app/models/renpy.rb). Rake tasks because
# building is the rake tasks' job and never a front end's: the app only serves
# what these wrote. Neither task calls a model or spends anything.
#
#   bin/rails 'renpy:export[The Lunar Cartographer]'   the opening, as a project folder
#   bin/rails 'renpy:build[The Lunar Cartographer]'    ...and built for the web, under /renpy/
#   PLAYTHROUGH=<id or token> bin/rails renpy:build    one game's turns instead
namespace :renpy do
  desc "Write a story's opening (or PLAYTHROUGH=<id or token>'s turns) as a Ren'Py project. Usage: rake 'renpy:export[<story id or title>]'"
  task :export, [ :story ] => :environment do |_task, args|
    export = RenpyTasks.export!(args[:story])
    path = export.write!

    puts "Wrote #{path}"
    puts "Build it with the Ren'Py SDK: bin/rails 'renpy:build[#{args[:story]}]'" if ENV["PLAYTHROUGH"].blank?
  end

  desc "Export, then build for the web with the Ren'Py SDK (TA_RENPY_SDK) into TA_RENPY_ROOT, served at /renpy/. Usage: rake 'renpy:build[<story id or title>]'"
  task :build, [ :story ] => :environment do |_task, args|
    export = RenpyTasks.export!(args[:story])
    destination = Renpy::Build.new(export).build!

    puts
    puts "Built #{destination}"
    puts "Served at /renpy/#{export.build_name}/ (and listed at /renpy/)"
  rescue Renpy::Build::Error => e
    abort e.message
  end
end

module RenpyTasks
  # `PLAYTHROUGH=` wins: one game's `scene_chain`. Otherwise the story named by
  # id or by title, and its opening.
  def self.export!(reference)
    if ENV["PLAYTHROUGH"].present?
      named = ENV["PLAYTHROUGH"]
      playthrough = Playthrough.find_by(id: named) || Playthrough.find_by(token: named)
      abort "No playthrough #{named.inspect}." if playthrough.nil?
      abort "Playthrough #{named.inspect} has no turns to export." if playthrough.scene_chain.empty?
      return Renpy::Export.playthrough(playthrough)
    end

    story = story!(reference)
    abort "#{story.title.inspect} has no opening scene to export." if story.opening_scene.nil?
    Renpy::Export.opening(story)
  end

  def self.story!(reference)
    story = if reference.to_s.match?(/\A\d+\z/)
      Story.find_by(id: reference)
    elsif reference.present?
      Story.find_by("LOWER(title) = ?", reference.to_s.strip.downcase)
    end
    return story if story

    known = Story.order(:id).pluck(:id, :title).map { |id, title| "##{id} #{title}" }
    abort "Name a story: rake 'renpy:build[<id or title>]'." +
          (known.any? ? " There is: #{known.join(", ")}" : " There are no stories at all -- try `bin/rails db:seed`.")
  end
end
