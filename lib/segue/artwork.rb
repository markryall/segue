# frozen_string_literal: true

require "digest"
require "fileutils"
require_relative "paths"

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
      path = track[:path].to_s
      return nil unless File.file?(path)

      cached(path) || extracted(path, from: path) || extracted(path, from: sibling(path))
    end

    def cached(path)
      file = cache_path(path)
      file if File.file?(file)
    end

    # ffmpeg treats cover art as a video stream, so this is one command for
    # both jobs: pulling the art out of a track, and converting a cover found
    # beside it. Either way a source with no image in it fails rather than
    # writing something empty, hence checking the file and not the status.
    def extracted(path, from:)
      return nil unless from

      file = cache_path(path)
      system(
        "ffmpeg", "-v", "error", "-y", "-i", from, "-an", "-frames:v", "1", file,
        out: File::NULL, err: File::NULL
      )
      return file if File.size?(file)

      FileUtils.rm_f file
      nil
    end

    def sibling(path)
      directory = File.dirname(path)
      SIBLINGS.each do |name|
        # Globbing from a base keeps brackets and braces in an album name from
        # being read as pattern syntax.
        match = Dir.glob("#{name}.{#{EXTENSIONS.join(",")}}", File::FNM_CASEFOLD, base: directory).min
        return File.join(directory, match) if match
      end
      nil
    end

    def cache_path(path)
      File.join(Segue::Paths.artwork, "#{Digest::SHA256.hexdigest(path)}.png")
    end
  end
end
