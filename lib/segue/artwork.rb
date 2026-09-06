# frozen_string_literal: true

require "digest"
require "fileutils"
require_relative "paths"
require_relative "source"

module Segue
  # Notifications and the player panel both want the album art. Finding it
  # means reading the track, so what comes back is kept - the same album turns
  # up over and over in a queue.
  module Artwork
    # Art embedded in the track is preferred, but plenty of libraries keep it
    # beside the file instead - these are the names mpv looks for, in the order
    # it looks for them.
    SIBLINGS = %w[cover front folder album albumart].freeze
    EXTENSIONS = %w[jpg jpeg png webp].freeze

    module_function

    # Whatever it started as, what comes out is a PNG in the cache, because
    # PNG is the one format the terminal graphics protocols take - so a single
    # file serves both the notification and the panel.
    def for(track)
      where = Segue::Source.location(track)
      return nil if Segue::Source.local?(where) && !File.file?(where)

      name = identity(track)
      cached(name) || extracted(name, from: where) || extracted(name, from: sibling(where))
    end

    # Art is cached against the library key where a track has one, so it is
    # still there when the same collection is played from somewhere else.
    def identity(track)
      key = track[:key].to_s
      key.empty? ? track[:path].to_s : key
    end

    def cached(name)
      file = cache_path(name)
      file if File.file?(file)
    end

    # ffmpeg treats cover art as a video stream, so this is one command for
    # both jobs: pulling the art out of a track, and converting a cover found
    # beside it. Either way a source with no image in it fails rather than
    # writing something empty, hence checking the file and not the status.
    #
    # It writes to a file of its own and moves that into place, because the
    # player looking up art for one track and the prefetch warming another can
    # land on the same album at the same time - and half a png in the cache
    # would stay there.
    def extracted(name, from:)
      return nil unless from

      file = cache_path(name)
      # ffmpeg picks the output format from the extension, so whatever makes
      # this name unique has to go in front of it rather than after
      scratch = "#{file.delete_suffix(".png")}-#{Process.pid}-#{Thread.current.object_id}.png"
      system(
        "ffmpeg", "-v", "error", "-y", "-i", from, "-an", "-frames:v", "1", scratch,
        out: File::NULL, err: File::NULL
      )
      return moved(scratch, file) if File.size?(scratch)

      FileUtils.rm_f scratch
      nil
    end

    def moved(scratch, file)
      FileUtils.mv scratch, file
      file
    end

    # Only a directory can be looked through for a cover - a remote track has
    # nothing beside it to find.
    def sibling(location)
      return nil unless Segue::Source.local?(location)

      directory = File.dirname(location)
      SIBLINGS.each do |name|
        # Globbing from a base keeps brackets and braces in an album name from
        # being read as pattern syntax.
        match = Dir.glob("#{name}.{#{EXTENSIONS.join(",")}}", File::FNM_CASEFOLD, base: directory).min
        return File.join(directory, match) if match
      end
      nil
    end

    def cache_path(name)
      File.join(Segue::Paths.artwork, "#{Digest::SHA256.hexdigest(name)}.png")
    end
  end
end
