require "test_helper"

# The SDK steps themselves are proven by `Renpy::ExportTest`'s lint test when
# an SDK is present; this is what a machine without one is told.
class Renpy::BuildTest < ActiveSupport::TestCase
  setup do
    story = create(:story)
    create(:scene, :opening, story: story, location: create(:location, story: story))
    @export = Renpy::Export.opening(story.reload)
  end

  def build(sdk) = Renpy::Build.new(@export, sdk: sdk, root: Dir.mktmpdir, io: nil)

  test "with no SDK the build says which setting to set, and builds nothing" do
    error = assert_raises(Renpy::Build::Error) { build(nil).build! }

    assert_match(/TA_RENPY_SDK/, error.message)
  end

  test "an SDK without web support is named as such" do
    Dir.mktmpdir do |dir|
      sdk = Pathname(dir)
      File.write(sdk.join("renpy.sh"), "#!/bin/sh\n")
      File.chmod(0o755, sdk.join("renpy.sh"))

      error = assert_raises(Renpy::Build::Error) { build(sdk).check_sdk! }
      assert_match(/web support/, error.message)
    end
  end

  test "an SDK of another Ren'Py release is refused" do
    Dir.mktmpdir do |dir|
      sdk = Pathname(dir)
      File.write(sdk.join("renpy.sh"), "#!/bin/sh\n")
      File.chmod(0o755, sdk.join("renpy.sh"))
      FileUtils.mkdir_p(sdk.join("web"))
      File.write(sdk.join("web/hash.txt"), "x")
      FileUtils.mkdir_p(sdk.join("renpy"))
      File.write(sdk.join("renpy/vc_version.py"), "version = '8.5.0.25000000'\n")

      error = assert_raises(Renpy::Build::Error) { build(sdk).check_sdk! }
      assert_match(/8\.5\.0.*#{Regexp.escape(Renpy::VERSION)}/, error.message)
    end
  end
end
