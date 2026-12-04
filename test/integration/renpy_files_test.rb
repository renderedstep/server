require "test_helper"

# `/renpy` serving a built scene. The fixture under
# test/fixtures/files/renpy/served is a stand-in build -- an index.html and an
# eight-byte renpy.wasm -- because what is under test is the serving, not
# Ren'Py.
class RenpyFilesTest < ActionDispatch::IntegrationTest
  FIXTURE = Rails.root.join("test/fixtures/files/renpy/served")

  setup do
    @root = Rails.configuration.x.renpy_root
    Rails.configuration.x.renpy_root = FIXTURE.to_s
  end

  teardown do
    Rails.configuration.x.renpy_root = @root
  end

  test "the engine is served as application/wasm, and revalidated rather than kept" do
    get "/renpy/story-1-fixture/renpy.wasm"

    assert_response :success
    assert_equal "application/wasm", response.media_type
    assert_equal "no-cache", response.headers["cache-control"]
    assert_equal "\0asm\1\0\0\0".b, response.body.b
  end

  test "a build's folder plays its index.html, and without the slash is sent to it" do
    get "/renpy/story-1-fixture/"
    assert_response :success
    assert_includes response.body, "A fixture build"

    get "/renpy/story-1-fixture"
    assert_redirected_to "/renpy/story-1-fixture/"

    get "/renpy"
    assert_redirected_to "/renpy/"
  end

  test "nothing outside the builds folder is reachable" do
    get "/renpy/story-1-fixture/../../export_test.rb"
    assert_response :not_found

    get "/renpy/%2e%2e/the-lunar-cartographer-opening.rpy"
    assert_response :not_found
  end

  test "a folder with no build in it is a 404, not an error" do
    Rails.configuration.x.renpy_root = Rails.root.join("tmp/renpy-nothing-here").to_s

    get "/renpy/"
    assert_response :not_found
  end
end
