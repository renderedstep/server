require "test_helper"

# `WRITING_MODE`: unset or anything but `off` offers both ways a game is told;
# `off` offers narrated alone. `WritingMode`'s header has the design.
class WritingModeTest < ActiveSupport::TestCase
  def with_writing_mode(value)
    prior = ENV["WRITING_MODE"]
    value.nil? ? ENV.delete("WRITING_MODE") : ENV["WRITING_MODE"] = value
    yield
  ensure
    prior.nil? ? ENV.delete("WRITING_MODE") : ENV["WRITING_MODE"] = prior
  end

  test "unset, it is on and every mode is offered" do
    with_writing_mode(nil) do
      assert WritingMode.on?
      assert_equal Playthrough::MODES, WritingMode.modes
    end
  end

  test "blank or any other word leaves it on" do
    [ "", "  ", "on", "1", "yes" ].each do |value|
      with_writing_mode(value) { assert WritingMode.on?, "#{value.inspect} should leave it on" }
    end
  end

  test "off, in any case and with spaces, offers narrated alone" do
    [ "off", "OFF", " Off " ].each do |value|
      with_writing_mode(value) do
        assert_not WritingMode.on?, "#{value.inspect} should turn it off"
        assert_equal %w[narrated], WritingMode.modes
      end
    end
  end
end
