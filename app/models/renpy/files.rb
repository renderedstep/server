# THE BUILT SCENES, SERVED AT `/renpy` by the same app at the same address as
# the play page: no new port, process or service. Mounted in config/routes.rb
# below the hosted-mode cut, so a hosted instance has no `/renpy` at all; host
# checking and forced HTTPS are middleware in front of the routes and cover it.
#
# A plain `Rack::Files` over `Renpy.root`, with two additions:
#
#   - a folder is served as its index.html, so `/renpy/` is the list of scenes
#     (`Renpy::Index`) and `/renpy/<build>/` plays one. A folder asked for
#     without its trailing slash is redirected to it first, because every link
#     in a build is relative to its folder;
#   - `Renpy.root` is read on every request rather than when the routes are
#     drawn, so a test can point it at a fixture build.
#
# Rack's own MIME table sends `.wasm` as `application/wasm`, which browsers
# require before they will compile it. `no-cache` makes a browser revalidate
# rather than keep a file for a year, as it would anything under public/; a
# rebuilt scene is a new folder anyway (`Renpy::Export#build_name`).
module Renpy
  class Files
    HEADERS = { "cache-control" => "no-cache" }.freeze

    def call(env)
      # Rails hands a mount `/renpy/x` for both `/renpy/x` and `/renpy/x/`, so
      # the request's own path is what says whether the slash was there.
      requested = (env["ORIGINAL_FULLPATH"] || env["REQUEST_URI"] || "").split("?").first.to_s
      inside = Rack::Utils.clean_path_info(Rack::Utils.unescape_path(env[Rack::PATH_INFO].to_s))

      if Renpy.root.join(inside.delete_prefix("/")).directory?
        return [ 301, { "location" => "#{requested}/" }, [] ] unless requested.end_with?("/")

        env = env.merge(Rack::PATH_INFO => "#{inside.chomp("/")}/index.html")
      end

      Rack::Files.new(Renpy.root.to_s, HEADERS).call(env)
    end
  end
end
