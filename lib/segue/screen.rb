# frozen_string_literal: true

require "io/console"
require "io/wait"

module Segue
  # The player panel, drawn with ANSI escapes rather than curses. Panels arrive
  # as the [colour, text] pairs the controller already builds, every line is
  # placed absolutely, and the whole frame goes out in one write - so there is
  # nothing to tear and no need for a second buffer to prevent it.
  #
  # Nothing here owns a grid of cells, which is the point: album art can be
  # handed straight to the terminal's graphics protocol, where curses would
  # have redrawn text over the top of an image it knew nothing about.
  class Screen
    ART_CELLS = 16
    ART_COLUMN = 48
    ART_ID = 1
    # Cells are about twice as tall as they are wide, so half as many rows as
    # columns keeps a square cover square.
    ART_ROWS = ART_CELLS / 2
    # The most base64 a single graphics escape is allowed to carry.
    CHUNK = 4096
    FALLBACK_SIZE = [24, 80].freeze
    GAP = 2
    LEFT = 2
    POLL_SECONDS = 0.2
    TOP = 1
    # The image hangs below the last line of text, so this is the first row
    # that is clear of it.
    ART_BOTTOM = TOP + 1 + ART_ROWS
    # C=1 leaves the text cursor where it was, and q=2 stops the terminal
    # answering - an "OK" would arrive on stdin and be read as a keypress.
    PLACEMENT = "a=T,f=100,i=#{ART_ID},c=#{ART_CELLS},r=#{ART_ROWS},C=1,q=2".freeze

    def initialize(output: $stdout, input: $stdin, size: nil)
      @output = output
      @input = input
      @size = size
      @art = nil
    end

    # Raw mode is what makes a keypress arrive on its own instead of waiting
    # for a return, and intr keeps ctrl-c raising rather than turning up as a
    # byte nothing is looking for. The alternate screen means quitting hands
    # back whatever was on the terminal before, not the last frame of a panel.
    def start
      @input.raw!(intr: true)
      write "\e[?1049h\e[?25l"
      self
    end

    def finish
      write "#{delete_art}\e[0m\e[?1049l\e[?25h"
      @input.cooked!
    end

    # The frame that sends art is the one frame that can wipe the screen, and it
    # has to: the text is about to be laid out around a picture that was not
    # there before, or spread back over where one has just gone.
    def render(lines, artwork: nil)
      artwork = nil unless room_for_art?
      picture = art(artwork)
      wipe = picture.empty? ? "" : "\e[2J"
      write wipe + frame(lines, artwork) + picture
    end

    # The wait is the poll: a key lands the moment it is pressed rather than at
    # the end of a sleep, and a quiet fifth of a second costs nothing.
    def key
      return nil unless @input.wait_readable(POLL_SECONDS)

      @input.getc
    rescue IO::WaitReadable, EOFError
      nil
    end

    private

    # Lines are clipped rather than left to wrap, since a long title wrapping
    # would shove everything below it down a row and, when there is art, run
    # underneath the image.
    def frame(lines, artwork)
      row, text = laid_out(lines, text_width(artwork))
      text + below(row, artwork)
    end

    # Hands back the row the panel ended on along with the escapes that draw
    # it, since what goes under the panel depends on how far down it reached.
    def laid_out(lines, width)
      row = TOP
      used = 0
      frame = +cursor(row, LEFT)
      lines.each do |colour, text|
        text.split("\n", -1).each_with_index do |part, index|
          unless index.zero?
            row += 1
            frame << "#{erase(width - used)}#{cursor(row, LEFT)}"
            used = 0
          end
          clipped = part[0, [width - used, 0].max].to_s
          next if clipped.empty?

          frame << colour(colour) << clipped
          used += clipped.length
        end
      end
      [row, "#{frame}\e[0m#{erase(width - used)}"]
    end

    # Erasing a run of cells rather than the rest of the row, because a
    # terminal that keeps the image in the cells it covers - wezterm does -
    # loses the picture along with anything else cleared out of them. The art
    # is only sent when it changes, so once rubbed out it would never come
    # back. This stops where the text stops.
    def erase(count)
      count.positive? ? "\e[#{count}X" : ""
    end

    # What a taller panel left behind is cleared from below the art rather
    # than from the end of the text, since the image hangs past the last line
    # and clearing to the end of the screen would cut through it.
    def below(row, artwork)
      floor = artwork ? [row + 1, ART_BOTTOM].max : row + 1
      "#{cursor(floor, 1)}\e[J"
    end

    # Curses pair 0 was the default pair - white on black rather than black on
    # black - so it reads as a reset here and not as colour zero.
    def colour(index)
      index.zero? ? "\e[0m" : "\e[38;5;#{index}m"
    end

    def cursor(row, column)
      "\e[#{row};#{column}H"
    end

    # A cover is a few hundred kilobytes of base64, which is no way to spend
    # every frame, so it only goes down the wire when there is a new one to
    # send. Terminal width counts as new, because the placement is measured in
    # cells and has to be redone when they move.
    def art(path)
      state = path && [path, columns]
      return "" if state == @art

      @art = state
      return delete_art unless state

      "#{delete_art}#{cursor(TOP + 1, ART_COLUMN)}#{transmit(path)}"
    end

    def transmit(path)
      # pack("m0") is strict base64 - the same thing the base64 gem does, but
      # without the gem, which is no longer there by default.
      data = [File.binread(path)].pack("m0")
      escapes = +""
      first = true
      until data.empty?
        chunk = data.slice!(0, CHUNK)
        # Only the first escape carries the placement; the rest are data, and
        # m=1 is what says another chunk is still coming.
        more = data.empty? ? 0 : 1
        keys = first ? "#{PLACEMENT},m=#{more}" : "m=#{more}"
        escapes << "\e_G#{keys};#{chunk}\e\\"
        first = false
      end
      escapes
    end

    def delete_art
      "\e_Ga=d,d=i,i=#{ART_ID},q=2\e\\"
    end

    def text_width(artwork)
      artwork ? ART_COLUMN - LEFT - GAP : columns - LEFT + 1
    end

    def room_for_art?
      columns >= ART_COLUMN + ART_CELLS
    end

    def columns
      size.last
    end

    def size
      @size || IO.console&.winsize || FALLBACK_SIZE
    rescue StandardError
      FALLBACK_SIZE
    end

    def write(escapes)
      @output.write escapes
      @output.flush
    end
  end
end
