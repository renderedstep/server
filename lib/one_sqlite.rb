# ONE SQLITE IN THE PROCESS: THE ENGINE CALLS THE SQLITE3 GEM'S.
#
# THE BUG IT IS FOR. The engine opens the database on a connection of its own,
# in the same process as Active Record's. They used to be two COPIES of SQLite:
# the engine's compiled into the extension, and the gem's compiled into the
# gem. Neither copy sees the other's locks, and POSIX file locks belong to the
# whole process. So when the engine closed its handle, the process lost the
# lock by which Active Record's connection says "somebody is using this
# database". The next process to open and close the file (`maker:answer`,
# `bin/rails runner`, a plain `sqlite3`) then believed it was the last,
# checkpointed, and deleted the write-ahead log and its index from under the
# server. The server's next writes went to a file no other process could see:
# turns were lost, and once a database failed its integrity check.
# test/integration/second_process_test.rb is that sequence.
#
# SO THE EXTENSION HAS NO SQLITE OF ITS OWN. It is built without the engine's
# bundled copy and calls SQLite only through the API table SQLite hands a
# loadable extension (ext/renderedstep/Cargo.toml). `.hand_over!` loads the
# extension, as a SQLite extension, into a connection of the gem's, and the
# table it is handed is the gem's: one copy in the process, the gem's, with the
# gem's own compile options (`sqlite_dbpage` among them, which
# `Playthrough::RustEngine.reading` reads). Until the table is handed over the
# engine can call no SQLite at all.
#
# AN EXTENSION THAT DOES NOT TAKE THE GEM'S SQLITE IS NOT LOADED.
# `Playthrough::RustEngine.extension` hands it over and refuses the extension
# if the handover fails or the engine then reports a different SQLite, so no
# turn is played on two. `bin/rails engine:build` asks the same of a new
# process and fails the build.
#
# PLAIN RUBY, no Rails: `engine:build` requires this without booting the app.
require "open3"
require "rbconfig"

module OneSqlite
  class NotShared < StandardError; end

  # Hands `extension` (the loaded `RenderedStep` module, from the library at
  # `library`) the API table of the gem's SQLite, by loading the same library
  # as a SQLite extension into a private connection, and checks that the
  # engine now calls that SQLite. Raises `NotShared` with the reason if not.
  def self.hand_over!(extension, library)
    require "sqlite3"
    connection = SQLite3::Database.new(":memory:")
    begin
      connection.enable_load_extension(true)
      connection.load_extension(library)
    rescue SQLite3::Exception, NoMethodError => e
      raise NotShared, "the sqlite3 gem could not load the extension as a SQLite extension (#{e.message})"
    ensure
      connection.close
    end
    return if extension.sqlite_version == SQLite3::SQLITE_LOADED_VERSION

    raise NotShared, "the engine calls SQLite #{extension.sqlite_version.inspect}, " \
                     "not the sqlite3 gem's #{SQLite3::SQLITE_LOADED_VERSION}"
  end

  # `.hand_over!` asked of a new process in `root`, with the library at
  # `library` (its path without the platform's suffix, as `require` takes it):
  # the gem and the extension as they are on disk now. First it asks that the
  # library call no SQLite at all before the handover -- the proof that it
  # carries none of its own. Answers the reason it failed, or nil.
  def self.refusal_in_new_process(root, library)
    script = <<~RUBY
      require #{__FILE__.dump}
      require ARGV[0]
      if (own = RenderedStep.sqlite_version)
        raise OneSqlite::NotShared, "the extension calls a SQLite of its own (\#{own}) before it is handed the gem's"
      end
      OneSqlite.hand_over!(RenderedStep, "\#{ARGV[0]}.\#{RbConfig::CONFIG.fetch("DLEXT")}")
    RUBY
    _, err, status = Open3.capture3(RbConfig.ruby, "-rbundler/setup", "-e", script, library, chdir: root)
    return nil if status.success?

    (err.lines.find { |line| line.match?(/NotShared|Error/) } || err).strip
  end
end
