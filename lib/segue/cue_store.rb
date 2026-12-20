# frozen_string_literal: true

module Segue
  # The library's cue points, kept to themselves since they have nothing to do
  # with the tags: one row per track key, mark and source, in a table a rescan
  # never touches. Expects @db, which the library includes it beside.
  module CueStore
    MANUAL = "manual"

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

    def clear_cue(key, name, source: MANUAL)
      @db.execute "DELETE FROM cues WHERE key = ? AND name = ? AND source = ?", [key, name.to_s, source]
    end
  end
end
