require "test_helper"

# THE REN'PY FRONT END IS REMOVED, so `/renpy` is an unknown path: no build
# list and no built scene is served from it. Asked for by removing every Ren'Py
# front end from this app.
class RenpyRemovedTest < ActionDispatch::IntegrationTest
  test "the old scene viewer is an unknown path, at its index and beneath it" do
    get "/renpy/"
    assert_response :not_found

    get "/renpy/story-1-fixture/index.html"
    assert_response :not_found
  end
end
