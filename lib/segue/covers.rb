# frozen_string_literal: true

require "open3"
require "sqlite3"
require_relative "artwork"
require_relative "library"
require_relative "paths"
require_relative "pool"

module Segue
  # One small cover for each album in the library, for anything that shows a
  # lot of them at once and can't go looking in the files itself - the phone.
  #
  # An album is the tracks in one folder with the same album tag. Going by the
  # folder alone would give everything in a folder of odds and ends the cover
  # of whichever came first.
  class Covers
    SCHEMA = <<~SQL
      CREATE TABLE IF NOT EXISTS covers (
        folder TEXT NOT NULL, album TEXT NOT NULL, stamp TEXT NOT NULL, image BLOB NOT NULL,
        PRIMARY KEY (folder, album)
      );
    SQL

    BOUND = 400
    SCALE = Segue::Artwork::SCALE.gsub(Segue::Artwork::BOUND.to_s, BOUND.to_s).freeze
    # Reading from one drive, which more at once would only slow down.
    WORKERS = 6
    PROGRESS = 500

    Album = Struct.new(:folder, :name, :tracks) do
      # Changes when tracks come, go or are retagged, so the cover is found again.
      def stamp
        "#{tracks.length}-#{tracks.map { |track| track[:mtime].to_i }.max}"
      end

      # Tracks of an album nearly always carry the same art or none, so there
      # is no need to try them all.
      def samples
        [tracks.first, tracks[tracks.length / 2], tracks.last].uniq.map { |track| track[:path] }
      end
    end

    def self.command
      new.run
    rescue Interrupt
      puts "stopped - run it again to carry on"
    end

    def initialize(library = Segue::Library.new, path: Segue::Paths.covers, out: $stdout)
      @library = library
      @out = out
      @db = SQLite3::Database.new(path)
      @db.execute_batch SCHEMA
    end

    # Albums that already have a cover are left alone unless they have changed.
    # Those with none are looked at every time, in case one has been added.
    def run
      root = @library.root
      return @out.puts("the collection isn't at #{root || "any known place"}") unless root && File.directory?(root)

      albums = self.albums
      forget(albums)
      due = due(albums)
      each_found(due) { |album, image| record(album, image) if image }
      @out.puts "#{count} of #{albums.length} albums have a cover"
    end

    def image(folder, album)
      @db.get_first_value("SELECT image FROM covers WHERE folder = ? AND album = ?", [folder, album])
    end

    def count
      @db.get_first_value("SELECT count(*) FROM covers")
    end

    def self.extract(path)
      image, = Open3.capture2("ffmpeg", "-nostdin", "-v", "error", "-i", path, "-an", "-frames:v", "1",
                              "-vf", SCALE, "-pix_fmt", "yuvj420p", "-q:v", "4", "-f", "mjpeg", "pipe:1",
                              err: File::NULL, binmode: true)
      image unless image.empty?
    end

    private

    def albums
      grouped = @library.tracks.group_by { |track| [folder(track[:key]), track[:album].to_s] }
      grouped.map { |(folder, name), tracks| Album.new(folder, name, tracks) }
    end

    def folder(key)
      key.include?("/") ? File.dirname(key) : ""
    end

    def due(albums)
      stamps = @db.execute("SELECT folder, album, stamp FROM covers").to_h { |*album, stamp| [album, stamp] }
      albums.reject { |album| stamps[[album.folder, album.name]] == album.stamp }
    end

    def forget(albums)
      known = albums.to_h { |album| [[album.folder, album.name], true] }
      gone = @db.execute("SELECT folder, album FROM covers").reject { |row| known[row] }
      @db.transaction { gone.each { |row| @db.execute("DELETE FROM covers WHERE folder = ? AND album = ?", row) } }
    end

    def each_found(albums)
      done = 0
      Segue::Pool.each(albums, workers: WORKERS, work: method(:find)) do |album, image|
        done += 1
        @out.puts "#{done}/#{albums.length} albums" if (done % PROGRESS).zero?
        next @out.puts("#{album.folder}: #{image.message}") if image.is_a?(StandardError)

        yield album, image
      end
    end

    def find(album)
      album.samples.each do |path|
        image = self.class.extract(path) if File.file?(path)
        return image if image
      end
      beside = Segue::Artwork.sibling(album.samples.first)
      beside && self.class.extract(beside)
    end

    def record(album, image)
      @db.execute <<~SQL, [album.folder, album.name, album.stamp, SQLite3::Blob.new(image)]
        INSERT INTO covers (folder, album, stamp, image) VALUES (?, ?, ?, ?)
        ON CONFLICT(folder, album) DO UPDATE SET stamp = excluded.stamp, image = excluded.image
      SQL
    end
  end
end
