# frozen_string_literal: true

require "json"
require "sqlite3"
require_relative "analyser"
require_relative "paths"

module Segue
  # What a listen found in files queued from disk rather than from the
  # library: their marks and loudness, by path. A file that has changed since
  # - a different size or mtime - or was listened to by an older version of
  # the analysis counts as not listened to at all.
  #
  # Kept apart from the library, so it works with nothing ever scanned, and so
  # the daemon writing it never waits on a segue analyse writing the library.
  class FileAnalysis
    SCHEMA = <<~SQL
      PRAGMA journal_mode = WAL;
      CREATE TABLE IF NOT EXISTS files (
        path TEXT PRIMARY KEY, size INTEGER NOT NULL, mtime INTEGER NOT NULL, version INTEGER NOT NULL,
        marks TEXT NOT NULL, lufs REAL, peak REAL
      );
    SQL

    # Only a store that already exists - a reader has nothing to find in one
    # that doesn't, and no reason to leave an empty one about.
    def self.existing
      new if File.exist?(Segue::Paths.file_analysis)
    end

    def initialize(path = Segue::Paths.file_analysis)
      @db = SQLite3::Database.new(path)
      @db.results_as_hash = true
      @db.busy_timeout = 1000
      @db.execute_batch SCHEMA
    end

    def analysed?(path)
      !current(path).nil?
    end

    def marks(path)
      current(path)&.fetch(:marks)
    end

    def loudness(path)
      current(path)&.fetch(:loudness)
    end

    def record(path, marks, loudness)
      stat = File.stat(path)
      values = [path, stat.size, stat.mtime.to_i, Segue::Analyser::VERSION, JSON.generate(marks),
                loudness&.fetch(:lufs), loudness&.fetch(:peak)]
      @db.execute <<~SQL, values
        INSERT INTO files (path, size, mtime, version, marks, lufs, peak) VALUES (?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(path) DO UPDATE SET size = excluded.size, mtime = excluded.mtime, version = excluded.version,
          marks = excluded.marks, lufs = excluded.lufs, peak = excluded.peak
      SQL
    end

    private

    def current(path)
      row = @db.get_first_row("SELECT * FROM files WHERE path = ?", [path])
      return unless row && fresh?(row, File.stat(path.to_s))

      { marks: JSON.parse(row["marks"]).transform_keys(&:to_sym),
        loudness: row["lufs"] && { lufs: row["lufs"], peak: row["peak"] } }
    rescue SystemCallError
      nil
    end

    def fresh?(row, stat)
      row["size"] == stat.size && row["mtime"] == stat.mtime.to_i && row["version"] == Segue::Analyser::VERSION
    end
  end
end
