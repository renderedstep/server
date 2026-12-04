# AN EXPORTED PROJECT -> A WEB BUILD under `Renpy.root/<build name>/`, by
# Ren'Py's own SDK. The second named exception to the zero-build-step rule
# (AGENTS.md); it runs from `rake renpy:build` and from nowhere else, so a page
# view can never start one.
#
# THE STEPS, each a documented `renpy.sh` command run without a screen (Ren'Py
# sets dummy video and audio drivers for them itself):
#
#   1. `launcher generate_gui` -- Ren'Py's standard interface (CC0 files), at
#      1920x1080, once per project folder. Without it Ren'Py falls back to a
#      bare text box with no side image.
#   2. the project's `gui_images`, twice, as the launcher does -- the second
#      for the phone layout. generate_gui writes code only; a project without
#      these images stops at the main menu with "could not find image".
#   3. `lint --error-code` -- exits 1 on an error in the script, so a broken
#      export stops here rather than in a browser.
#   4. `launcher web_build --destination` into a fresh folder, then moved into
#      place, so the served folder is never half-written.
#
# web_build needs the SDK's web support unzipped into `<sdk>/web` by hand
# (the launcher's own installer needs a window); docs/local-deploy.md has the
# downloads.
module Renpy
  class Build
    class Error < StandardError; end

    # The interface size Ren'Py generates. Placeholders scale to its height.
    WIDTH = 1920
    HEIGHT = 1080

    attr_reader :export, :sdk, :root

    def initialize(export, sdk: Renpy.sdk, root: Renpy.root, io: $stdout)
      @export = export
      @sdk = sdk
      @root = Pathname(root)
      @io = io
    end

    # Runs every step and returns the served folder.
    def build!
      check_sdk!
      project = Renpy.projects.join(export.name)
      export.write!(project)

      unless project.join("game/gui.rpy").exist?
        renpy!("launcher", "generate_gui", project.to_s, "--start", "--width", WIDTH.to_s, "--height", HEIGHT.to_s,
               "--template", sdk.join("gui").to_s)
      end
      renpy!(project.to_s, "gui_images")
      renpy!(project.to_s, "gui_images", env: { "RENPY_VARIANT" => "small phone" })
      renpy!(project.to_s, "lint", "--error-code")

      destination = root.join(export.build_name)
      staging = root.join(".#{export.build_name}.building")
      FileUtils.rm_rf(staging)
      FileUtils.mkdir_p(root)
      renpy!("launcher", "web_build", project.to_s, "--destination", staging.to_s)
      FileUtils.rm_rf(destination)
      FileUtils.mv(staging, destination)

      Renpy::Index.new(root).write!
      destination
    ensure
      FileUtils.rm_rf(staging) if staging
    end

    # Lints an exported project without building it. True when Ren'Py found no
    # error; the report is written to `io`.
    def lint(project)
      check_sdk!(web: false)
      _, status = run(project.to_s, "lint", "--error-code")
      status.success?
    end

    def check_sdk!(web: true)
      raise Error, "No Ren'Py SDK: set TA_RENPY_SDK to the folder holding renpy.sh (docs/local-deploy.md)." if sdk.nil?
      raise Error, "#{sdk} has no renpy.sh" unless sdk.join("renpy.sh").executable?
      if web && !sdk.join("web/hash.txt").exist?
        raise Error, "#{sdk} has no web support: unzip renpy-#{VERSION}-web.zip into it so web/ sits beside renpy.sh"
      end

      found = sdk.join("renpy/vc_version.py").read[/^version = '([\d.]+)'/, 1].to_s
      return if found.start_with?("#{VERSION}.")

      raise Error, "#{sdk} is Ren'Py #{found.presence || "of an unknown version"}; these steps are written against #{VERSION}"
    end

    private

    def renpy!(*args, env: {})
      output, status = run(*args, env: env)
      raise Error, "renpy.sh #{args.join(" ")} failed (exit #{status.exitstatus}):\n#{output.lines.last(20).join}" unless status.success?

      output
    end

    # renpy.sh is run directly with an argument list -- no shell -- and its
    # progress lines (carriage-return redraws) are cut down to the last one.
    def run(*args, env: {})
      @io&.puts "renpy.sh #{args.join(" ")}"
      output, status = Open3.capture2e(env, sdk.join("renpy.sh").to_s, *args, chdir: sdk.to_s)
      output = output.split(/\r|\n/).reject(&:blank?).last(40).join("\n")
      @io&.puts output if args.include?("lint")
      [ output, status ]
    end
  end
end
