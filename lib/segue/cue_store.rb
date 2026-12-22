# frozen_string_literal: true

module Segue
  # The library's cue points, kept to themselves since they have nothing to do
  # with the tags: one row per track key, mark and source, in a table a rescan
  # never touches. Expects @db, which the library includes it beside.
  module CueStore
    MANUAL = "manual"
    DETECTED = "detected"

    CUE_SCHEMA = <<~SQL
      -- Cue points live apart from the tags, keyed by track key rather than
      -- id, so a rescan - which rewrites tags and sweeps what has gone - never
      -- touches them. One row per source, so a mark set by hand and one found
      -- by listening can both be kept, with the hand-set one winning.
      CREATE TABLE IF NOT EXISTS cues (
        key TEXT NOT NULL, name TEXT NOT NULL, source TEXT NOT NULL, seconds REAL NOT NULL,
        PRIMARY KEY (key, name, source)
      );

      -- Which files have been listened to, and as they were then: a file whose
      -- size or mtime has changed since, or one analysed by an older version
      -- of the analysis, is due again.
      CREATE TABLE IF NOT EXISTS analysis (
        key TEXT PRIMARY KEY, size INTEGER, mtime INTEGER, version INTEGER NOT NULL
      );

      -- How loud a listen found each track: integrated loudness in LUFS and
      -- sample peak in dBFS, which playback evens out.
      CREATE TABLE IF NOT EXISTS loudness (
        key TEXT PRIMARY KEY, lufs REAL NOT NULL, peak REAL NOT NULL
      );
    SQL

    # The marks for each key asked about, a hand-set mark taking the place of
    # a detected one. Keys with no marks are left out.
    def cues(keys)
      keys = keys.compact.uniq
      return {} if keys.empty?

      rows = @db.execute <<~SQL, keys
        SELECT key, name, seconds FROM cues WHERE key IN (#{(["?"] * keys.length).join(",")})
        ORDER BY source = '#{MANUAL}', name
      SQL
      rows.each_with_object({}) do |row, marks|
        (marks[row["key"]] ||= {})[row["name"].to_sym] = row["seconds"]
      end
    end

    # Every mark on one track, with where each came from - for showing them,
    # where cues gives only the ones that win.
    def cue_sources(key)
      @db.execute("SELECT name, source, seconds FROM cues WHERE key = ? ORDER BY seconds", [key]).map do |row|
        { name: row["name"].to_sym, source: row["source"], seconds: row["seconds"] }
      end
    end

    def set_cue(key, name, seconds, source: MANUAL)
      @db.execute <<~SQL, [key, name.to_s, source, seconds.to_f]
        INSERT INTO cues (key, name, source, seconds) VALUES (?, ?, ?, ?)
        ON CONFLICT(key, name, source) DO UPDATE SET seconds = excluded.seconds
      SQL
    end

    # What a listen found replaces whatever the last one did, all at once, so
    # a mark that is no longer there doesn't linger. Hand-set marks are left
    # alone.
    def record_analysis(track, marks, version, loudness: nil)
      transaction do
        @db.execute "DELETE FROM cues WHERE key = ? AND source = ?", [track[:key], DETECTED]
        marks.each { |name, seconds| set_cue(track[:key], name, seconds, source: DETECTED) }
        record_loudness(track[:key], loudness)
        @db.execute <<~SQL, [track[:key], track[:size], track[:mtime], version]
          INSERT INTO analysis (key, size, mtime, version) VALUES (?, ?, ?, ?)
          ON CONFLICT(key) DO UPDATE SET size = excluded.size, mtime = excluded.mtime, version = excluded.version
        SQL
      end
    end

    # Tracks never listened to, changed since, or analysed by an older
    # version - with the size and mtime they have now, to record against.
    def unanalysed(version)
      rows = @db.execute <<~SQL, [version]
        SELECT tracks.* FROM tracks LEFT JOIN analysis ON analysis.key = tracks.key
        WHERE analysis.key IS NULL OR analysis.version < ?
          OR analysis.size IS NOT tracks.size OR analysis.mtime IS NOT tracks.mtime
        ORDER BY tracks.id
      SQL
      rows.map { |row| track(row) }
    end

    # { lufs:, peak: } for each key asked about that has been measured.
    def loudness(keys)
      keys = keys.compact.uniq
      return {} if keys.empty?

      rows = @db.execute("SELECT * FROM loudness WHERE key IN (#{(["?"] * keys.length).join(",")})", keys)
      rows.to_h { |row| [row["key"], { lufs: row["lufs"], peak: row["peak"] }] }
    end

    def record_loudness(key, loudness)
      @db.execute "DELETE FROM loudness WHERE key = ?", [key]
      return unless loudness

      @db.execute "INSERT INTO loudness (key, lufs, peak) VALUES (?, ?, ?)", [key, loudness[:lufs], loudness[:peak]]
    end

    def clear_cue(key, name, source: MANUAL)
      @db.execute "DELETE FROM cues WHERE key = ? AND name = ? AND source = ?", [key, name.to_s, source]
    end
  end
end
