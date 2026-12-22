# frozen_string_literal: true

module Segue
  # Where each of the screen's panes goes, worked out from the size of the
  # terminal and whether there is art to make room for. Mixed into Screen.
  module ScreenLayout
    ART_CELLS = 16
    # Cells are about twice as tall as they are wide, so half as many rows as
    # columns keeps a square cover square.
    ART_ROWS = ART_CELLS / 2
    FALLBACK_SIZE = [24, 80].freeze
    GAP = 2
    # The margin either side grows with the terminal, so a wide one isn't all
    # crammed against its left edge - within these bounds, in columns.
    MARGIN_SHARE = 0.04
    MIN_MARGIN = 2
    MAX_MARGIN = 8
    # Narrower than this beside the art, and the art is left out instead.
    MIN_TEXT = 30
    TOP = 1
    # The image hangs below the last line of the top pane, so this is the
    # first row that is clear of it, and where the list starts.
    ART_BOTTOM = TOP + 1 + ART_ROWS

    # How many columns a full width pane has, for laying out what goes in it.
    def width
      full_width
    end

    # How many rows the list pane has, so whatever fills it can scroll to fit.
    def list_rows
      regions(nil)[:list][1]
    end

    private

    # [first row, height, width] for each pane. The top pane is as tall as the
    # art, so the list starts in the same place whether or not there is any.
    def regions(artwork)
      rows = size.first
      top = [ART_BOTTOM - TOP, rows - TOP].min
      {
        top: [TOP, top, text_width(artwork)],
        list: [ART_BOTTOM, [rows - ART_BOTTOM, 0].max, full_width],
        footer: [rows, 1, full_width]
      }
    end

    def body_regions
      rows = size.first
      { body: [TOP, [rows - TOP, 0].max, full_width], footer: [rows, 1, full_width] }
    end

    def text_width(artwork)
      artwork ? art_column - GAP - left : full_width
    end

    # Everything between the margins.
    def full_width
      [columns - (2 * margin), 0].max
    end

    # The first column text is drawn in.
    def left
      margin + 1
    end

    # The art sits against the right margin.
    def art_column
      columns - margin - ART_CELLS + 1
    end

    def margin
      (columns * MARGIN_SHARE).round.clamp(MIN_MARGIN, MAX_MARGIN)
    end

    def room_for_art?
      art_column - GAP - left >= MIN_TEXT
    end

    def columns
      size.last
    end

    def size
      @size || IO.console&.winsize || FALLBACK_SIZE
    rescue StandardError
      FALLBACK_SIZE
    end
  end
end
