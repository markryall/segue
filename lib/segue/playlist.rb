# frozen_string_literal: true

require "yaml"
require_relative "cues"
require_relative "file_analysis"
require_relative "duration"
require_relative "library"
require_relative "paths"
require_relative "queue"
require_relative "track"

module Segue
  # The queue seen as a running order: what is coming, when each track is due
  # to start and when it all runs out, with a cursor to pick a track and keys
  # to move or drop it.
  #
  # It works on the queue's own files, so the player and the queue subcommands
  # in another shell see the same thing - and since either can change the
  # queue under the other, the cursor follows the file it was on rather than
  # a position, which the head being played off would otherwise shift.
  class Playlist
    MARKER = "▸ "
    BLANK = "  "

    # Marks come from the library, read fresh on every frame so a cue set
    # from another shell shows up in the times straight away - and for a
    # track queued from a file, from what the daemon heard listening to it.
    def initialize(marks: method(:library_marks), file_marks: method(:listened_marks))
      @marks = marks
      @file_marks = file_marks
      @cursor = 0
      @selected = nil
      @offset = 0
      @cache = {}
    end

    def up
      select(@cursor - 1)
    end

    def down
      select(@cursor + 1)
    end

    # Moving swaps the selected track with its neighbour, and the cursor goes
    # with it.
    def move_up
      shift(-1)
    end

    def move_down
      shift(1)
    end

    def remove
      Segue::Queue.remove(@cursor) { nil } if @cursor < entries.length
      @selected = nil
    end

    # Start times for each track in turn and the time the last one ends.
    # Without a first start - the player is paused, stopped, or will not carry
    # on by itself - there is nothing to count from, so there are no times.
    # Each track is on air from its cue in until it hands over to the next,
    # which the overlap - how much of an ending the next track plays over -
    # brings forward when there is no start-next mark to say where.
    def self.schedule(cues, first_start, overlap)
      return [[nil] * cues.length, nil] unless first_start

      starts = [first_start]
      cues.each_cons(2) { |previous, _| starts << (starts.last + previous.air(overlap)) }
      starts = [] if cues.empty?
      finish = cues.empty? ? first_start : starts.last + cues.last.length
      [starts, finish]
    end

    # The pane: a header summing up the running order, then as many tracks as
    # fit in the rows given, scrolled to keep the cursor in view.
    def lines(rows, first_start: nil, overlap: 0)
      tracks = load
      follow(tracks)
      cues = cues_for(tracks.map(&:last))
      starts, finish = self.class.schedule(cues, first_start, overlap)
      visible = [rows - 1, 0].max
      scroll(visible, tracks.length)

      header(cues, finish) + tracks.each_with_index.drop(@offset).take(visible).flat_map do |(_, track), index|
        row(track, cues[index], index, starts[index])
      end
    end

    private

    def entries
      Segue::Queue.entries
    end

    def cues_for(tracks)
      marks = @marks.call(tracks.filter_map { |track| track[:key] })
      tracks.map do |track|
        Segue::Cues.new(track[:length], track[:key] ? marks[track[:key]] : @file_marks.call(track[:path]))
      end
    end

    def listened_marks(path)
      @files ||= Segue::FileAnalysis.existing
      @files&.marks(path)
    end

    # Only an index that already exists is read - with nothing scanned there
    # are no cues.
    def library_marks(keys)
      return {} if keys.empty?

      @library ||= Segue::Library.new if File.exist?(Segue::Paths.library)
      @library ? @library.cues(keys) : {}
    end

    # Each queued file is read once and kept while it stays in the queue. A
    # file's identity is its inode rather than its name, since swapping two
    # tracks renames their files rather than rewriting them.
    def load
      tracks = entries.filter_map do |path|
        stat = File.stat(path)
        identity = [stat.ino, stat.size, stat.mtime]
        @cache[identity] ||= YAML.load_file(path)
        [path, @cache[identity], identity]
      rescue Errno::ENOENT
        nil
      end
      @cache = @cache.slice(*tracks.map(&:last))
      tracks.map { |path, track, _| [path, track] }
    end

    def follow(tracks)
      paths = tracks.map(&:first)
      @cursor = paths.index(@selected) || @cursor
      @cursor = @cursor.clamp(0, [paths.length - 1, 0].max)
      @selected = paths[@cursor]
    end

    def select(index)
      paths = entries
      return if paths.empty?

      @cursor = index.clamp(0, paths.length - 1)
      @selected = paths[@cursor]
    end

    def shift(direction)
      paths = entries
      target = @cursor + direction
      return unless @cursor < paths.length && target.between?(0, paths.length - 1)

      Segue::Queue.swap(@cursor, target) { nil }
      select(target)
    end

    def scroll(visible, count)
      @offset = @cursor if @cursor < @offset
      @offset = @cursor - visible + 1 if visible.positive? && @cursor >= @offset + visible
      @offset = @offset.clamp(0, [count - visible, 0].max)
    end

    def header(cues, finish)
      return [[8, "Playlist empty - queue tracks with segue add or segue queue"], [0, "\n"]] if cues.empty?

      total = cues.sum(&:length)
      count = cues.length
      parts = [[6, "Playlist"], [8, "  #{count} #{count == 1 ? "track" : "tracks"}  "],
               [0, Segue::Duration.clock(total)]]
      parts += [[8, "  ends "], [0, Segue::Duration.time_of_day(finish)]] if finish
      parts + [[0, "\n"]]
    end

    # Position first, since it is what segue remove and segue swap take, then
    # the times in fixed width columns so they line up down the list.
    def row(track, cues, index, start)
      selected = index == @cursor
      parts = [[selected ? 6 : 0, selected ? MARKER : BLANK], [8, format("%3d  ", index)]]
      parts << [5, "#{Segue::Duration.time_of_day(start)}  "] if start
      parts << [8, "#{Segue::Duration.clock(cues.length).rjust(5)}  "]
      parts << [selected ? 15 : 2, Segue::Track.title(track)]
      parts += [[8, "  "], [11, track[:artist]]] if Segue::Track.present?(track[:artist])
      parts + [[0, "\n"]]
    end
  end
end
