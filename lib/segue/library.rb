# frozen_string_literal: true

require "sqlite3"
require_relative "cue_store"
require_relative "paths"

module Segue
  # An index of the tags in a music collection.
  #
  # Kept in sqlite so a search is a query rather than a parse - hearken held
  # the same thing in a delimited flat file, which had to be read into memory
  # in full before the first search could run.
  #
  # Tracks are keyed by their path relative to the collection root, which is
  # also what an object store holds them under, so the index stays meaningful
  # when the files are somewhere other than the drive they were scanned from.
  class Library
    include Segue::CueStore

    SCHEMA = <<~SQL
      PRAGMA journal_mode = WAL;
      PRAGMA synchronous = NORMAL;

      CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT);

      CREATE TABLE IF NOT EXISTS tracks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        key TEXT NOT NULL UNIQUE,
        title TEXT, artist TEXT, album TEXT, albumartist TEXT,
        length INTEGER, number TEXT, date TEXT,
        size INTEGER, mtime INTEGER, generation INTEGER
      );

      -- Cue points live apart from the tags, keyed by track key rather than
      -- id, so a rescan - which rewrites tags and sweeps what has gone - never
      -- touches them. One row per source, so a mark set by hand and one found
      -- by listening can both be kept, with the hand-set one winning.
      CREATE TABLE IF NOT EXISTS cues (
        key TEXT NOT NULL, name TEXT NOT NULL, source TEXT NOT NULL, seconds REAL NOT NULL,
        PRIMARY KEY (key, name, source)
      );

      CREATE VIRTUAL TABLE IF NOT EXISTS search USING fts5(
        title, artist, album, albumartist,
        content = 'tracks', content_rowid = 'id', tokenize = 'unicode61'
      );

      CREATE TRIGGER IF NOT EXISTS tracks_ai AFTER INSERT ON tracks BEGIN
        INSERT INTO search(rowid, title, artist, album, albumartist)
        VALUES (new.id, new.title, new.artist, new.album, new.albumartist);
      END;

      CREATE TRIGGER IF NOT EXISTS tracks_ad AFTER DELETE ON tracks BEGIN
        INSERT INTO search(search, rowid, title, artist, album, albumartist)
        VALUES ('delete', old.id, old.title, old.artist, old.album, old.albumartist);
      END;

      -- Marking an unchanged track as still present updates only scanned_at, and
      -- rewriting its search rows for that would cost more than the rest of a
      -- rescan put together. IS NOT rather than <> so a tag going to or from
      -- null still counts as a change.
      CREATE TRIGGER IF NOT EXISTS tracks_au AFTER UPDATE ON tracks
      WHEN old.title IS NOT new.title OR old.artist IS NOT new.artist
        OR old.album IS NOT new.album OR old.albumartist IS NOT new.albumartist
      BEGIN
        INSERT INTO search(search, rowid, title, artist, album, albumartist)
        VALUES ('delete', old.id, old.title, old.artist, old.album, old.albumartist);
        INSERT INTO search(rowid, title, artist, album, albumartist)
        VALUES (new.id, new.title, new.artist, new.album, new.albumartist);
      END;
    SQL

    LIMIT = 50

    UPSERT = <<~SQL
      INSERT INTO tracks (key, title, artist, album, albumartist, length, number, date, size, mtime, generation)
      VALUES (:key, :title, :artist, :album, :albumartist, :length, :number, :date, :size, :mtime, :generation)
      ON CONFLICT(key) DO UPDATE SET
        title = excluded.title, artist = excluded.artist, album = excluded.album,
        albumartist = excluded.albumartist, length = excluded.length, number = excluded.number,
        date = excluded.date, size = excluded.size, mtime = excluded.mtime,
        generation = excluded.generation
    SQL

    def initialize(path = Segue::Paths.library)
      @db = SQLite3::Database.new(path)
      @db.results_as_hash = true
      @db.execute_batch SCHEMA
    end

    def root
      @root ||= @db.get_first_value "SELECT value FROM meta WHERE key = 'root'"
    end

    def root=(value)
      @db.execute <<~SQL, [value]
        INSERT INTO meta (key, value) VALUES ('root', ?)
        ON CONFLICT(key) DO UPDATE SET value = excluded.value
      SQL
      @root = value
    end

    def count
      @db.get_first_value "SELECT count(*) FROM tracks"
    end

    # Size and mtime for everything already indexed, read in one go - the
    # scanner asks about every file it walks, and a query per file would cost
    # more than the walk itself.
    def fingerprints
      @db.execute("SELECT key, size, mtime FROM tracks").to_h do |row|
        [row["key"], [row["size"], row["mtime"]]]
      end
    end

    def upsert(attributes)
      @db.execute UPSERT, attributes
    end

    # Scans are numbered rather than timestamped - two scans within the same
    # second would share a timestamp, and sweep would then spare everything the
    # second one didn't walk.
    def next_generation
      generation = @db.get_first_value("SELECT value FROM meta WHERE key = 'generation'").to_i + 1
      @db.execute <<~SQL, [generation]
        INSERT INTO meta (key, value) VALUES ('generation', ?)
        ON CONFLICT(key) DO UPDATE SET value = excluded.value
      SQL
      generation
    end

    # A file that was indexed but not walked this time has gone from the
    # collection. Rows are matched on the scan that touched them rather than
    # emptying the table first, so an interrupted scan leaves the index intact.
    def sweep(generation)
      @db.execute "DELETE FROM tracks WHERE generation IS NULL OR generation < ?", [generation]
      @db.changes
    end

    def touch(key, generation)
      @db.execute "UPDATE tracks SET generation = ? WHERE key = ?", [generation, key]
    end

    def transaction(&)
      @db.transaction(&)
    end

    def close
      @db.close
    end

    # One more than asked for, so the caller can say there is more to see
    # without paying for a second query to count it.
    def search(text, limit: LIMIT)
      terms = self.class.terms(text)
      return [] if terms.empty?

      rows = @db.execute <<~SQL, [terms, limit + 1]
        SELECT tracks.* FROM search
        JOIN tracks ON tracks.id = search.rowid
        WHERE search MATCH ? ORDER BY rank LIMIT ?
      SQL
      rows.map { |row| track(row) }
    end

    # Ids are given back in the order they were asked for, repeats and all -
    # queueing the same track twice is a reasonable thing to want, and the
    # order is the order it will play in.
    def fetch(ids)
      return [] if ids.empty?

      wanted = ids.uniq
      rows = @db.execute "SELECT * FROM tracks WHERE id IN (#{(["?"] * wanted.length).join(",")})", wanted
      found = rows.to_h { |row| [row["id"], track(row)] }
      ids.filter_map { |id| found[id] }
    end

    # fts5 reads punctuation as query syntax, so searching for "ok computer!"
    # would be a parse error rather than no matches. Words only, and every one
    # a prefix, so half an artist's name still finds them.
    def self.terms(text)
      text.to_s.scan(/\w+/).map { |word| "#{word}*" }.join(" ")
    end

    private

    def track(row)
      {
        id: row["id"],
        key: row["key"],
        path: root ? File.join(root, row["key"]) : row["key"],
        title: row["title"],
        artist: row["artist"],
        album: row["album"],
        length: row["length"]
      }
    end
  end
end
