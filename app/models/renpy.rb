# A SCENE OF THE GAME AS A REN'PY VISUAL NOVEL, written from records the game
# already holds and served by this app under `/renpy`.
#
# Three parts, one per file:
#
#   Renpy::Export  records -> a Ren'Py project folder (`game/script.rpy`)
#   Renpy::Build   that folder -> a web build, by Ren'Py's own SDK
#   Renpy::Files   the built folders, served at `/renpy` (config/routes.rb)
#
# THE SDK IS OPTIONAL AND OUTSIDE THE REPOSITORY. Ren'Py's build tool is the
# second named exception to the zero-build-step rule (AGENTS.md): only the
# `renpy:` rake tasks run it, the app boots and serves without it, and the test
# suite skips what needs it. docs/local-deploy.md says how to fetch it.
#
# NOTHING HERE CALLS A MODEL. Every word and every placement comes from a row;
# a front end never builds a scene, the rake tasks do (lib/tasks/renpy.rake).
module Renpy
  # The Ren'Py release the SDK steps and docs/local-deploy.md are written
  # against. `Renpy::Build` reads the SDK's own version and refuses another.
  VERSION = "8.6.2".freeze

  # Ren'Py's licence page. Ren'Py games "must be distributed in a manner that
  # satisfies the LGPL", and the page that lists the builds links here.
  LICENSE_URL = "https://www.renpy.org/doc/html/license.html".freeze

  # WHERE BUILDS ARE SERVED FROM: `TA_RENPY_ROOT`, else storage/renpy. Outside
  # public/ on purpose -- production tells browsers to keep everything in
  # public/ for a year, and a rebuilt scene must not go stale.
  def self.root = Pathname(Rails.configuration.x.renpy_root)

  # THE REN'PY SDK FOLDER (the one holding renpy.sh, with web/ unzipped into
  # it): `TA_RENPY_SDK`, or nil when this machine has none.
  def self.sdk
    path = Rails.configuration.x.renpy_sdk
    Pathname(path) if path.present?
  end

  # Where an export is written before it is built. It is regenerated from
  # records every time, so it lives in tmp/ and is never served.
  def self.projects = Rails.root.join("tmp/renpy")
end
