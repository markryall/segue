# frozen_string_literal: true

require "digest"
require "fileutils"
require_relative "paths"

module Segue
  # Notifications carry the album art when there is any to carry. Finding it
  # means reading the file, so what comes back is kept - the same album turns
  # up over and over in a queue.
  module Artwork
    # Art embedded in the file is preferred, but plenty of libraries keep it
    # beside the track instead - these are the names mpv looks for, in the
    # order it looks for them.
    SIBLINGS = %w[cover front folder album albumart].freeze
    EXTENSIONS = %w[jpg jpeg png webp].freeze

    module_function

    # PNG rather than JPEG because it is the one format the terminal graphics
    # protocols take, so the same cached file can be shown in the player too.
    def for(track)
      path = track[:path].to_s
      return nil unless File.file?(path)

      cached(path) || embedded(path) || sibling(path)
    end

    def cached(path)
      file = cache_path(path)
      file if File.file?(file)
    end

    # ffmpeg treats cover art as a video stream, so a file without any fails
    # here rather than writing something empty - hence checking the file and
    # not just the exit status.
    def embedded(path)
      file = cache_path(path)
      system(
        "ffmpeg", "-v", "error", "-y", "-i", path, "-an", "-frames:v", "1", file,
        out: File::NULL, err: File::NULL
      )
      return file if File.size?(file)

      FileUtils.rm_f file
      nil
    end

    def sibling(path)
      directory = File.dirname(path)
      SIBLINGS.each do |name|
        # Globbing from a base keeps brackets and braces in album names from
        # being read as patterns.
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
