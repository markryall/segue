# frozen_string_literal: true

require "yaml"
require_relative "duration"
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

    def initialize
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
    # The overlap is how much of each track's ending the next one plays over.
    def self.schedule(lengths, first_start, overlap)
      return [[nil] * lengths.length, nil] unless first_start

      starts = [first_start]
      lengths.each_cons(2) { |previous, _| starts << (starts.last + previous.to_i - overlap) }
      starts = [] if lengths.empty?
      finish = lengths.empty? ? first_start : starts.last + lengths.last.to_i
      [starts, finish]
    end

    # The pane: a header summing up the running order, then as many tracks as
    # fit in the rows given, scrolled to keep the cursor in view.
    def lines(rows, first_start: nil, overlap: 0)
      tracks = load
      follow(tracks)
      starts, finish = self.class.schedule(tracks.map { |_, track| track[:length] }, first_start, overlap)
      visible = [rows - 1, 0].max
      scroll(visible, tracks.length)

      header(tracks, finish) + tracks.each_with_index.drop(@offset).take(visible).flat_map do |(_, track), index|
        row(track, index, starts[index])
      end
    end

    private

    def entries
      Segue::Queue.entries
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

    def header(tracks, finish)
      return [[8, "Playlist empty - queue tracks with segue add or segue queue"], [0, "\n"]] if tracks.empty?

      total = tracks.sum { |_, track| track[:length].to_i }
      count = tracks.length
      parts = [[6, "Playlist"], [8, "  #{count} #{count == 1 ? "track" : "tracks"}  "],
               [0, Segue::Duration.clock(total)]]
      parts += [[8, "  ends "], [0, Segue::Duration.time_of_day(finish)]] if finish
      parts + [[0, "\n"]]
    end

    # Position first, since it is what segue remove and segue swap take, then
    # the times in fixed width columns so they line up down the list.
    def row(track, index, start)
      selected = index == @cursor
      parts = [[selected ? 6 : 0, selected ? MARKER : BLANK], [8, format("%3d  ", index)]]
      parts << [5, "#{Segue::Duration.time_of_day(start)}  "] if start
      parts << [8, "#{Segue::Duration.clock(track[:length]).rjust(5)}  "]
      parts << [selected ? 15 : 2, Segue::Track.title(track)]
      parts += [[8, "  "], [11, track[:artist]]] if Segue::Track.present?(track[:artist])
      parts + [[0, "\n"]]
    end
  end
end
