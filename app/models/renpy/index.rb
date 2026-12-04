# THE PAGE AT `/renpy/`: a list of the built scenes under `Renpy.root`, newest
# first, and the Ren'Py licence link. Ren'Py's engine is mostly MIT, but parts
# of it are LGPL 2.1, and its licence page asks a game to link the licence, in
# the wording used below (Ren'Py's own suggestion); this is the page that links
# to every scene, so the link lives here.
#
# A static file written by `Renpy::Build` after every build, so serving it is
# the same file server as everything else under `/renpy`.
module Renpy
  class Index
    def initialize(root = Renpy.root)
      @root = Pathname(root)
    end

    def builds
      return [] unless @root.directory?

      @root.children
           .select { |dir| dir.directory? && !dir.basename.to_s.start_with?(".") && dir.join("index.html").file? }
           .sort_by { |dir| [ -dir.mtime.to_f, dir.basename.to_s ] }
    end

    def html
      items = builds.map do |dir|
        name = ERB::Util.html_escape(dir.basename.to_s)
        %(      <li><a href="#{name}/index.html">#{name}</a> <small>built #{dir.mtime.utc.strftime("%Y-%m-%d %H:%M")} UTC</small></li>)
      end

      <<~HTML
        <!doctype html>
        <html lang="en">
          <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <title>Scenes</title>
          </head>
          <body>
            <h1>Scenes</h1>
            <ul>
        #{items.any? ? items.join("\n") : "      <li>Nothing built yet: run <code>bin/rails renpy:build</code>.</li>"}
            </ul>
            <p>Made with Ren'Py #{Renpy::VERSION}. This program contains free software licensed
            under a number of licenses, including the GNU Lesser General Public License. A
            complete list of software is available at <a href="#{LICENSE_URL}">#{LICENSE_URL}</a>.</p>
          </body>
        </html>
      HTML
    end

    def write!
      FileUtils.mkdir_p(@root)
      File.write(@root.join("index.html"), html)
    end
  end
end
