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

    # The panel draws art a few hundred pixels across and a notification shows
    # it smaller still, so none of what a gatefold scan or a 4000 square cover
    # holds ever reaches a screen - and keeping it is not free: one such cover
    # ran to 33MB against the 450KB a bounded one takes.
    BOUND = 600

    # min() rather than the box on its own, so the long edge is brought down to
    # BOUND without art that is already smaller being stretched up to it.
    SCALE = "scale='min(#{BOUND},iw)':'min(#{BOUND},ih)':force_original_aspect_ratio=decrease".freeze

    # Art extracted before it was bounded is replaced the next time it is asked
    # for. This is twice what a bounded png can hold even at sixteen bits a
    # channel, so a replacement can never be made twice.
    MAX_BYTES = 4 * 1024 * 1024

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
      return nil unless File.file?(file)

      oversized?(file) ? bounded(file) : file
    end

    def oversized?(file)
      File.size(file) > MAX_BYTES
    end

    # Scaled from the cached png rather than from the track it came out of, so
    # art warmed before a drive was detached - which is the whole reason for
    # warming a cache - can still be brought down to size afterwards. Whatever
    # goes wrong here, the oversized file is better than no art at all.
    def bounded(file)
      scratch = scratch_path(file)
      system(
        "ffmpeg", "-v", "error", "-y", "-i", file, "-vf", SCALE, scratch,
        out: File::NULL, err: File::NULL
      )
      return file unless File.size?(scratch)

      moved(scratch, file)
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
      scratch = scratch_path(file)
      system(
        "ffmpeg", "-v", "error", "-y", "-i", from, "-an", "-frames:v", "1", "-vf", SCALE, scratch,
        out: File::NULL, err: File::NULL
      )
      return moved(scratch, file) if File.size?(scratch)

      FileUtils.rm_f scratch
      nil
    end

    # ffmpeg picks the output format from the extension, so whatever makes this
    # name unique has to go in front of it rather than after.
    def scratch_path(file)
      "#{file.delete_suffix(".png")}-#{Process.pid}-#{Thread.current.object_id}.png"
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
