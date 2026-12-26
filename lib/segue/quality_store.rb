# frozen_string_literal: true

module Segue
  # What was found of how each track sounds, kept apart from the tags like the
  # cues are. Expects @db, which the library includes it beside.
  module QualityStore
    # Bump this when the measuring changes, and every track is due again.
    QUALITY_VERSION = 1

    # kbps is what the track sounds like, and bitrate what it claims.
    QUALITY_SCHEMA = <<~SQL
      CREATE TABLE IF NOT EXISTS quality (
        key TEXT PRIMARY KEY, codec TEXT, bitrate INTEGER, cliff INTEGER, kbps INTEGER,
        size INTEGER, mtime INTEGER, version INTEGER NOT NULL
      );
    SQL

    def record_quality(track, found)
      found ||= {}
      measured = found.values_at(:codec, :bitrate, :cliff, :kbps)
      @db.execute <<~SQL, [track[:key], *measured, track[:size], track[:mtime], QUALITY_VERSION]
        INSERT OR REPLACE INTO quality (key, codec, bitrate, cliff, kbps, size, mtime, version)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      SQL
    end

    def unmeasured
      rows = @db.execute <<~SQL, [QUALITY_VERSION]
        SELECT tracks.* FROM tracks LEFT JOIN quality ON quality.key = tracks.key
        WHERE quality.key IS NULL OR quality.version < ?
          OR quality.size IS NOT tracks.size OR quality.mtime IS NOT tracks.mtime
        ORDER BY tracks.id
      SQL
      rows.map { |row| track(row) }
    end

    # { key => { codec:, bitrate:, cliff:, kbps: } } for those asked about.
    def quality(keys)
      keys = keys.compact.uniq
      return {} if keys.empty?

      rows = @db.execute("SELECT * FROM quality WHERE key IN (#{(["?"] * keys.length).join(",")})", keys)
      rows.to_h do |row|
        [row["key"], { codec: row["codec"], bitrate: row["bitrate"], cliff: row["cliff"], kbps: row["kbps"] }]
      end
    end

    def quality_counts
      row = @db.get_first_row <<~SQL
        SELECT sum(kbps >= 1411) AS "lossless", sum(kbps BETWEEN 256 AND 1410) AS "256k and up",
          sum(kbps BETWEEN 192 AND 255) AS "192k to 255k", sum(kbps BETWEEN 160 AND 191) AS "160k to 191k",
          sum(kbps < 160) AS "under 160k", sum(kbps IS NULL) AS "unreadable"
        FROM quality JOIN tracks USING (key)
      SQL
      row.transform_values(&:to_i)
    end
  end
end
