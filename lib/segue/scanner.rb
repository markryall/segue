# frozen_string_literal: true

require "find"
require_relative "ffmpeg"
require_relative "library"
require_relative "queue"

module Segue
  # Walks a collection and feeds what ffmpeg finds into the library.
  #
  # Reading tags means running ffmpeg over the file, which is the whole cost of
  # a scan - so anything whose size and mtime are unchanged since last time is
  # left alone and only marked as still present.
  class Scanner
    BATCH = 500
    PROGRESS = 1000

    def initialize(library = Segue::Library.new, out: $stdout)
      @library = library
      @out = out
    end

    # Where was scanned last time, unless told otherwise.
    def scan(root = nil)
      root ||= @library.root
      raise ArgumentError, "say what to scan: segue scan /Volumes/music" unless root

      root = File.expand_path(root)
      raise ArgumentError, "#{root} is not a directory" unless File.directory?(root)

      start(root)
      audio_files(root).each_slice(BATCH) do |batch|
        @library.transaction { batch.each { |path| index(root, path) } }
      end
      finish
    end

    private

    # Nothing special is needed for a root that moved, or for scanning a
    # different collection entirely - sweep drops whatever this run didn't
    # walk, so the previous root's tracks go on their own.
    def start(root)
      @library.root = root
      @generation = @library.next_generation
      @known = @library.fingerprints
      @started = Time.now
      @count = 0
      @tagged = 0
    end

    def finish
      removed = @library.sweep(@generation)
      report
      @out.puts "#{@library.count} tracks indexed, #{@tagged} tagged, #{removed} gone"
    end

    def index(root, path)
      key = path.delete_prefix("#{root}/")
      stat = File.stat(path)
      fingerprint = [stat.size, stat.mtime.to_i]
      @count += 1
      if @known[key] == fingerprint
        @library.touch(key, @generation)
      else
        @library.upsert attributes(key, path, fingerprint)
        @tagged += 1
      end
      report if (@count % PROGRESS).zero?
    end

    def attributes(key, path, (size, mtime))
      tags = Segue::Ffmpeg.new(path)
      {
        key: key, title: tags.title, artist: tags.artist, album: tags.album,
        albumartist: tags.albumartist, length: tags.time, number: tags.track,
        date: tags.date, size: size, mtime: mtime, generation: @generation
      }
    end

    # Dotted directories hold caches and trash rather than music, and on the
    # music drive .Spotlight-V100 is large enough to be worth not descending.
    def audio_files(root)
      Enumerator.new do |yielder|
        Find.find(root) do |path|
          Find.prune if path != root && hidden?(File.basename(path))
          yielder << path if audio?(path)
        end
      end
    end

    # One leading dot is the convention that marks something hidden. More than
    # one is a band being clever, and taking any leading dot for a hidden one
    # pruned the whole of ...And You Will Know Us by the Trail of Dead out of
    # the index without a word about it.
    def hidden?(name)
      name.start_with?(".") && !name.start_with?("..")
    end

    def audio?(path)
      File.file?(path) && Segue::Queue::EXTENSIONS.include?(File.extname(path).downcase)
    end

    def report
      elapsed = Time.now - @started
      rate = @count.positive? ? (@count / elapsed).round : 0
      @out.puts "#{@count} files in #{elapsed.round}s (#{rate}/s), #{@tagged} tagged"
    end
  end
end
