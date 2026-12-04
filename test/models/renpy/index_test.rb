require "test_helper"

class Renpy::IndexTest < ActiveSupport::TestCase
  test "lists each built folder, skips one still being built, and links Ren'Py's licence" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("story-1-abc"))
      File.write(root.join("story-1-abc/index.html"), "")
      FileUtils.mkdir_p(root.join(".story-2-def.building"))
      File.write(root.join(".story-2-def.building/index.html"), "")
      FileUtils.mkdir_p(root.join("empty"))

      Renpy::Index.new(root).write!
      html = root.join("index.html").read

      assert_includes html, %(<a href="story-1-abc/index.html">story-1-abc</a>)
      assert_not_includes html, "story-2-def"
      assert_not_includes html, %(href="empty/)
      assert_includes html, %(<a href="#{Renpy::LICENSE_URL}">)
      assert_includes html, "GNU Lesser General Public License"
    end
  end

  test "with nothing built it says how to build" do
    Dir.mktmpdir do |dir|
      assert_includes Renpy::Index.new(dir).html, "bin/rails renpy:build"
    end
  end
end
