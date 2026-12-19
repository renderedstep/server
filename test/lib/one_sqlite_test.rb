require "test_helper"

# `OneSqlite`: the engine calls the sqlite3 gem's SQLite and no other. Against
# the real extension when it is built (`bin/rails engine:build`); skipped
# otherwise, as test/lib/rust_engine_extension_test.rb is. What one SQLite
# keeps from happening is test/integration/second_process_test.rb.
class OneSqliteTest < ActiveSupport::TestCase
  LIBRARY = "#{Playthrough::RustEngine::EXTENSION}.#{RbConfig::CONFIG.fetch("DLEXT")}".freeze

  setup do
    skip "the Rust engine's extension is not built (bin/rails engine:build)" unless File.exist?(LIBRARY)
  end

  test "the built extension loads, and calls the sqlite3 gem's SQLite" do
    assert_not_nil Playthrough::RustEngine.extension, Playthrough::RustEngine.load_error
    assert_equal SQLite3::SQLITE_LOADED_VERSION, RenderedStep.sqlite_version
  end

  test "the built extension calls no SQLite until it is handed the gem's" do
    assert_nil OneSqlite.refusal_in_new_process(Rails.root.to_s, Playthrough::RustEngine::EXTENSION)
  end

  test "a library the gem cannot load as a SQLite extension is refused" do
    Playthrough::RustEngine.extension
    error = assert_raises(OneSqlite::NotShared) { OneSqlite.hand_over!(RenderedStep, "/nonexistent/renderedstep_native.so") }

    assert_match "could not load the extension", error.message
  end

  test "an extension that calls some other SQLite is refused" do
    Playthrough::RustEngine.extension
    other = Module.new { def self.sqlite_version = "3.0.0" }
    error = assert_raises(OneSqlite::NotShared) { OneSqlite.hand_over!(other, LIBRARY) }

    assert_match "not the sqlite3 gem's #{SQLite3::SQLITE_LOADED_VERSION}", error.message
  end

  test "an extension that does not take the gem's SQLite is not loaded, and the turn says why" do
    engine = Playthrough::RustEngine
    memo = %i[@extension @load_error]
    saved = memo.select { |name| engine.instance_variable_defined?(name) }.index_with { |name| engine.instance_variable_get(name) }
    memo.each { |name| engine.remove_instance_variable(name) if engine.instance_variable_defined?(name) }

    OneSqlite.stub(:hand_over!, ->(*) { raise OneSqlite::NotShared, "the engine calls SQLite \"3.0.0\"" }) do
      assert_nil engine.extension
      assert_match "NotShared", engine.load_error
      assert_match "bin/rails engine:build", engine.unplayable.notice
    end
  ensure
    memo.each { |name| engine.remove_instance_variable(name) if engine.instance_variable_defined?(name) }
    saved&.each { |name, value| engine.instance_variable_set(name, value) }
  end
end
